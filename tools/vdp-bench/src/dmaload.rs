//! DMA loading (SPEC §3.4): the same steps as tools/vdp-dmaload.py, which
//! stays the reference. read_hex + stream build the 64 KB the card drives
//! into 0000-FFFF; send + wait talk to the card's loader port (commands I,
//! S, F, M, A, X of firmware/src/loader.c).
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

/// The program's bytes by address (None where the file has none).
pub fn read_hex(text: &str) -> Result<Vec<Option<u8>>, String> {
    let mut img = vec![None; 65536];
    for line in text.lines() {
        let line = line.trim();
        let Some(hex) = line.strip_prefix(':') else { continue };
        let b: Vec<u8> = (0..hex.len() / 2)
            .map(|i| u8::from_str_radix(&hex[2 * i..2 * i + 2], 16))
            .collect::<Result<_, _>>()
            .map_err(|_| format!("not hex: {line}"))?;
        if b.len() < 5 || b.iter().fold(0u8, |a, &x| a.wrapping_add(x)) != 0 {
            return Err(format!("bad checksum: {line}"));
        }
        let (n, addr, kind) = (b[0] as usize, (b[1] as usize) << 8 | b[2] as usize, b[3]);
        if b.len() < 5 + n {
            return Err(format!("short record: {line}"));
        }
        match kind {
            0 => (0..n).for_each(|i| img[(addr + i) & 0xFFFF] = Some(b[4 + i])),
            1 => break,
            _ => {}
        }
    }
    Ok(img)
}

/// The 65,536 bytes for 0000-FFFF: the image in every copy of a RAM of
/// `size` bytes (incomplete decoding), `fill` elsewhere.
pub fn stream(img: &[Option<u8>], size: usize, fill: u8) -> Result<Vec<u8>, String> {
    if !(256..=65536).contains(&size) || !size.is_power_of_two() {
        return Err("RAM size must be a power of two from 0.25 to 64 KB".into());
    }
    if let Some(a) = (size..65536).find(|&a| img[a].is_some()) {
        return Err(format!("the program reaches {a:04X}, past {size} bytes of RAM"));
    }
    let mut out = vec![fill; 65536];
    for (a, v) in img.iter().enumerate().take(size) {
        if let Some(v) = v {
            for base in (0..65536).step_by(size) {
                out[base + a] = *v;
            }
        }
    }
    Ok(out)
}

/// What send and wait need of a port.
pub trait Link {
    fn put(&mut self, b: &[u8]) -> Result<(), String>;
    /// One byte, or None after `t`.
    fn get(&mut self, t: Duration) -> Option<u8>;
}

fn read(l: &mut dyn Link, n: usize, t: Duration) -> Vec<u8> {
    let end = Instant::now() + t;
    let mut out = vec![];
    while out.len() < n {
        let left = end.saturating_duration_since(Instant::now());
        match l.get(left) {
            Some(b) => out.push(b),
            None => break,
        }
        if left.is_zero() {
            break;
        }
    }
    out
}

fn line(l: &mut dyn Link) -> String {
    let end = Instant::now() + Duration::from_secs(2);
    let mut out = vec![];
    while !out.ends_with(b"\r\n") {
        let left = end.saturating_duration_since(Instant::now());
        if left.is_zero() {
            break;
        }
        match l.get(left) {
            Some(b) => out.push(b),
            None => break,
        }
    }
    String::from_utf8_lossy(&out).trim().to_string()
}

fn cmd(l: &mut dyn Link, b: &[u8], what: &str) -> Result<(), String> {
    l.put(b)?;
    let r = read(l, 1, Duration::from_secs(2));
    if r != b"K" {
        return Err(format!("card: {what} failed ({r:?})"));
    }
    Ok(())
}

/// Send the stream and arm the card; returns the bytes sent (only 64-byte
/// blocks that differ from the fill go over).
pub fn send(
    l: &mut dyn Link,
    data: &[u8],
    fill: u8,
    clock_khz: u16,
    timeout_s: u8,
    progress: &mut dyn FnMut(f32),
) -> Result<usize, String> {
    l.put(b"I")?;
    let id = line(l);
    if !id.starts_with("cosmac-loader") {
        return Err(format!("no cosmac-loader on that port ({id:?})"));
    }
    l.put(b"S")?;
    if line(l).is_empty() {
        return Err("this loader has no DMA loading (firmware too old?)".into());
    }
    cmd(l, &[b'F', fill], "fill")?;
    let mut sent = 0;
    for at in (0..65536).step_by(64) {
        let chunk = &data[at..at + 64];
        if chunk.iter().any(|&b| b != fill) {
            let mut m = vec![b'M', at as u8, (at >> 8) as u8, 64];
            m.extend_from_slice(chunk);
            cmd(l, &m, &format!("write {at:04X}"))?;
            sent += 64;
        }
        progress((at + 64) as f32 / 65536.0);
    }
    cmd(l, &[b'A', clock_khz as u8, (clock_khz >> 8) as u8, timeout_s], "arm")?;
    Ok(sent)
}

/// Poll the loader until the load ends: Ok(true) when done. Each new state
/// line goes to `say`. Setting `stop` cancels (the loader's X).
pub fn wait(l: &mut dyn Link, say: &mut dyn FnMut(String), stop: &AtomicBool) -> Result<bool, String> {
    let mut last = String::new();
    while !stop.load(Ordering::Relaxed) {
        std::thread::sleep(Duration::from_millis(200));
        l.put(b"S")?;
        let s = line(l);
        if s != last {
            say(format!("card: {s}"));
            last = s.clone();
        }
        if s.starts_with("done") || s.starts_with("aborted") || s == "idle" {
            return Ok(s.starts_with("done"));
        }
    }
    cmd(l, b"X", "cancel")?;
    Ok(false)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::VecDeque;

    /// A card that speaks loader.c's DMA commands.
    struct Fake {
        mem: Vec<u8>,
        out: VecDeque<u8>,
        inbuf: Vec<u8>,
        polls: u32,
    }
    impl Link for Fake {
        fn put(&mut self, b: &[u8]) -> Result<(), String> {
            self.inbuf.extend_from_slice(b);
            loop {
                let need = match self.inbuf.first() {
                    None => return Ok(()),
                    Some(b'F') => 2,
                    Some(b'A') => 4,
                    Some(b'M') if self.inbuf.len() >= 4 => 4 + self.inbuf[3] as usize,
                    Some(b'M') => usize::MAX,
                    _ => 1,
                };
                if self.inbuf.len() < need {
                    return Ok(());
                }
                let c: Vec<u8> = self.inbuf.drain(..need).collect();
                let reply: &[u8] = match c[0] {
                    b'I' => b"cosmac-loader 1 fake\r\n",
                    b'S' => {
                        self.polls += 1;
                        if self.polls < 4 { b"armed\r\n" } else { b"done, 65536 bytes\r\n" }
                    }
                    b'F' => {
                        self.mem = vec![c[1]; 65536];
                        b"K"
                    }
                    b'M' => {
                        let at = c[1] as usize | (c[2] as usize) << 8;
                        self.mem[at..at + c[3] as usize].copy_from_slice(&c[4..]);
                        b"K"
                    }
                    _ => b"K",
                };
                self.out.extend(reply);
            }
        }
        fn get(&mut self, _t: Duration) -> Option<u8> {
            self.out.pop_front()
        }
    }

    #[test]
    fn stream_mirrors_and_loads() {
        let hex = ":0300000071F43068\n:02010000AA55FE\n:00000001FF\n";
        let img = read_hex(hex).unwrap();
        let s = stream(&img, 32768, 0xC4).unwrap();
        assert_eq!(&s[0..3], &[0x71, 0xF4, 0x30]);
        assert_eq!(&s[0x8000..0x8003], &[0x71, 0xF4, 0x30]);
        assert_eq!(&s[0x8100..0x8102], &[0xAA, 0x55]);
        assert_eq!(s[3], 0xC4);
        assert!(stream(&img, 3000, 0).is_err());
        let mut f = Fake { mem: vec![], out: VecDeque::new(), inbuf: vec![], polls: 0 };
        let n = send(&mut f, &s, 0xC4, 1790, 60, &mut |_| {}).unwrap();
        assert_eq!(n, 4 * 64);
        assert_eq!(f.mem, s);
        let mut said = vec![];
        assert!(wait(&mut f, &mut |x| said.push(x), &AtomicBool::new(false)).unwrap());
        assert_eq!(said.last().unwrap(), "card: done, 65536 bytes");
    }

    #[test]
    fn bad_checksum() {
        assert!(read_hex(":0300000071F43069\n").is_err());
    }
}
