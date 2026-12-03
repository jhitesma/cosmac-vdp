// Headless reference CPU: Emma 02's CDP1802 execution code (extracted at build time by
// extract.py into emma1802.inc) compiled against stubs for its GUI, with a flat 64 KiB
// memory. Drives the CPU from a stimulus file and prints a trace for compare.mjs.
//
// usage: emma1802 image.bin stimulus.bin > trace
//   image.bin     64 KiB memory image; the CPU starts as after reset (X = P = R0 = 0)
//   stimulus.bin  4 bytes per step: EF bits (bit n-1 = EFn is 1), INP bus value,
//                 INT (1 = /INTERRUPT asserted), unused
// Trace, one line per event, then one per step:
//   o N V       OUT N, byte V          i N V   INP N (0 for opcode 68), byte V
//   w A V       memory write           s C D DF X P T Q IE IDLE R0..RF   (step: C cycles)
// One step is an interrupt response, one idle cycle, or one instruction, matching
// CPU1802.step() in model/cpu1802.js.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

typedef uint8_t Byte;
typedef uint16_t Word;

// Constants from Emma 02's main.h / cdp1802.h (values matter only where compared).
#define SYSTEM00 1
#define CPU1801 2
#define CPU1802 3
#define CPU1804 4
#define CPU1805 5
#define LAPTIME_Q 1
#define LAPTIME_OUT 2
#define STATE_FETCH_1 5
#define STATE_FETCH_2 0
#define STATE_EXECUTE_1 1
#define STATE_EXECUTE_1_LBR 2
#define STATE_EXECUTE_2_LBR 3
enum { RUN = 1, LOAD = 2 };
enum { MEM_TYPE_OPCODE = 1, MEM_TYPE_OPERAND, MEM_TYPE_OPCODE_RSHR, MEM_TYPE_OPCODE_RSHL,
  MEM_TYPE_OPCODE_BPZ, MEM_TYPE_OPCODE_BGE, MEM_TYPE_OPCODE_BM, MEM_TYPE_OPCODE_BL,
  MEM_TYPE_OPCODE_LSKP, MEM_TYPE_OPCODE_SKP, MEM_TYPE_OPCODE_LBR_SLOT, MEM_TYPE_OPCODE_LDV,
  MEM_TYPE_OPCODE_LDL, MEM_TYPE_OPCODE_LDL_SLOT, MEM_TYPE_OPCODE_LDRL, MEM_TYPE_OPCODE_LDRL_SLOT,
  MEM_TYPE_OPERAND_LD_2, MEM_TYPE_OPERAND_LD_3, MEM_TYPE_OPERAND_LD_5, MEM_TYPE_OPERAND_LDR_2,
  MEM_TYPE_OPERAND_LDR_3, MEM_TYPE_OPERAND_LDR_5, MEM_TYPE_OPCODE_RLDL,
  LABEL_TYPE_BRANCH, LABEL_TYPE_JUMP, LABEL_TYPE_SUB };

// Enough of wxString for the trace code, which never runs (trace_ is false).
struct wxString {
  std::string s;
  wxString() {}
  wxString(const char *c) : s(c) {}
  template <class... A> int Printf(const char *f, A... a) {
    char b[256]; snprintf(b, sizeof b, f, a...); s = b; return 0;
  }
  wxString operator+(const wxString &o) const { wxString r; r.s = s + o.s; return r; }
  wxString &operator+=(const char *c) { s += c; return *this; }
  bool operator==(const wxString &o) const { return s == o.s; }
  bool operator!=(const wxString &o) const { return s != o.s; }
  size_t Len() const { return s.size(); }
  int Replace(const char *, const char *) { return 0; }
};

static Byte mem[65536];
static Byte stimInp;            // bus value for INP in the current step

struct Computer {               // Emma's machine object: front-panel LEDs, debugger, I/O
  void showMrdLed(int) {} void showMwrLed(int) {} void showDataLeds(Byte) {}
  void showDmaLed() {} void showIntLed() {}
  void showCycleAddress(Word) {} void showCycleData(Byte) {}
  Byte readMemDataType(Word, uint64_t *) { return MEM_TYPE_OPCODE; }
  void writeMemDataType(Word, Byte) {} void writeMemLabelType(Word, Byte) {}
  void switchQ(int) {} Byte getFlipFlopQ() { return 0; }
  int getIoGroup() { return 0; } Word getOutValue(int) { return 0; }
  template <class... A> bool ioGroupCdp1870(A...) { return false; }
  void out(Byte n, Word, Byte v) { printf("o %d %d\n", n, v); }
  Byte in(Byte n, Word) { printf("i %d %d\n", n, stimInp); return stimInp; }
};
struct Main {
  void addressLog(Word) {}
  template <class... A> void debugTrace(A...) {}
  template <class... A> void chip8DebugTrace(A...) {}
  template <class... A> void eventShowTextMessage(A...) {}
  void eventUpdateLedStatus(bool, int) {}
  template <class... A> wxString getAssemblySep(A...) { return wxString(); }
  int getLapTimeTrigger() { return 0; }
  bool isDiagActive() { return false; }
  void lapTime() {}
  template <class... A> void writeSepDatatype(A...) {}
};
struct Defined { bool defined = false; struct { int portNumber[2] = {-1, -1}; } outputWrite; };
static struct { bool dmaInReset_defined = false; Defined vis1870Configuration, vip2KVideoConfiguration; }
  currentComputerConfiguration;
static Computer *p_Computer = new Computer;
static Main *p_Main = new Main;

// The members the extracted code uses, initialised as Emma's initCpu (zeroed start-up
// registers) and resetCpu leave them for an 1802 in run mode.
class Cdp1802 {
public:
  Byte accumulator_ = 0, bus_ = 0, ci_ = 0, cie_ = 1, cpuMode_ = RUN, cpuState_ = STATE_FETCH_1,
       ctrMode_ = 0, ctrRunning_ = 0, dataFlag_ = 0, dataPointer_ = 0, efFlags_ = 0xF, flipFlopQ_ = 0,
       idle_ = 0, instructionCode_ = 0, interruptEnable_ = 1, programCounter_ = 0, registerB_ = 0,
       registerT_ = 0, scrtProgramCounter_ = 0;
  int clear_ = 1, cpuType_ = CPU1802;
  long steps_ = -1;
  Word address_ = 0, scratchpadRegister_[16] = {0};
  uint64_t cpuCycles_ = 0, instructionCounter_ = 0;
  bool readyToReceiveData[4] = {false, false, false, false};
  bool singleStateStep_ = false, skipMachineCycleAfterIdle_ = false, skipTrace_ = false,
       skipTraceHb_ = false, startHiddenBranchTrace_ = false, startHiddenTrace_ = false,
       stopHiddenBranchTrace_ = false, stopHiddenTrace_ = false, trace_ = false,
       traceChip8Int_ = false, traceDma_ = false, traceInt_ = false;
  wxString traceBuffer_, lastTraceBuffer_;

  Byte readMem(Word a) { return mem[a]; }
  void writeMem(Word a, Byte v, bool) { mem[a] = v; printf("w %d %d\n", a, v); }
  void machineCycle() {}
  void decCounter() {} void playSaveLoad() {} void singleStateStep() {}
  void psaveAmplitudeChange(int) {}
  void setRegisterB(Byte b) { registerB_ = b; }
  void cpuCycleFetch2() {} void cpuCycleExecute2_1805() {}   // 1804/1805 only

  void setEf(int flag, int value);
  bool interrupt();
  void cpuCycleFetch();
  void cpuCycleExecute1();
  void cpuCycleExecute1_LBR();
  void cpuCycleExecute2_LBR();
  void cpuCycleFinalize();
  void step(Byte ef, bool intReq);
};

#include "emma1802.inc"

// One step, in the order Emma's Computer::cpuInstruction and Cdp1802::cpuCycleStep run
// them: EF lines are sampled, an interrupt is taken between instructions or while idle,
// an idle CPU repeats IDL's execute cycle, otherwise fetch and execute one instruction.
void Cdp1802::step(Byte ef, bool intReq) {
  for (int n = 1; n <= 4; n++) setEf(n, (ef >> (n - 1)) & 1 ? 0 : 1);   // EFn = 1: pin low
  if (intReq && interruptEnable_ && clear_ == 1 &&
      (cpuState_ == STATE_FETCH_1 || (cpuState_ == STATE_EXECUTE_1 && instructionCode_ == 0))) {
    interrupt();
    return;
  }
  if (cpuState_ == STATE_EXECUTE_1 && idle_) { cpuCycleExecute1(); return; }
  cpuCycles_ += numberOfCycles1802[readMem(scratchpadRegister_[programCounter_])];
  cpuCycleFetch();
  if (cpuState_ == STATE_EXECUTE_1) cpuCycleExecute1();
  else { cpuCycleExecute1_LBR(); cpuCycleExecute2_LBR(); }
}

int main(int argc, char **argv) {
  if (argc != 3) { fprintf(stderr, "usage: emma1802 image.bin stimulus.bin\n"); return 2; }
  FILE *f = fopen(argv[1], "rb");
  if (!f || fread(mem, 1, sizeof mem, f) != sizeof mem) { fprintf(stderr, "bad image %s\n", argv[1]); return 1; }
  fclose(f);
  std::vector<Byte> stim;
  f = fopen(argv[2], "rb");
  if (!f) { fprintf(stderr, "no stimulus %s\n", argv[2]); return 1; }
  for (int c; (c = fgetc(f)) != EOF;) stim.push_back((Byte)c);
  fclose(f);

  Cdp1802 cpu;
  for (size_t k = 0; k + 3 < stim.size(); k += 4) {
    stimInp = stim[k + 1];
    uint64_t before = cpu.cpuCycles_;
    cpu.step(stim[k], stim[k + 2] != 0);
    printf("s %d %d %d %d %d %d %d %d %d", (int)(cpu.cpuCycles_ - before), cpu.accumulator_,
           cpu.dataFlag_, cpu.dataPointer_, cpu.programCounter_, cpu.registerT_, cpu.flipFlopQ_,
           cpu.interruptEnable_, cpu.idle_);
    for (int i = 0; i < 16; i++) printf(" %d", cpu.scratchpadRegister_[i]);
    printf("\n");
  }
  return 0;
}
