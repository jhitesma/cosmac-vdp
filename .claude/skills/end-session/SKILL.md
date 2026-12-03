---
name: end-session
description: "Use when the user signals end-of-session (\"wrap up\", \"ending here\", \"EOD\", \"let's stop\", \"good for now\", \"/end-session\"). Updates plans/outstanding-questions.md with anything resolved or raised this session, then rewrites pickup-prompt.md so the next session can resume cold."
---

# End session

Goal: leave the next session able to pick up without you in the room.

## Steps

1. **Sweep this session.** Identify:
   - What got decided, built, or committed (spec, reference model, firmware,
     bring-up results, schematic, PCB, dev container).
   - What's still mid-stride or unanswered.
   - New concerns that surfaced (additions to `plans/outstanding-questions.md`).
   - Concerns that resolved (decisions made, data sheet checks, spikes completed).

2. **Check the tree is in a good state.**
   - Run `make test`. If it fails, say so plainly in the pickup prompt; don't
     paper over it.
   - If the firmware changed, run `make fw` too.
   - If a hardware revision changed this session (netlist, schematic, PCB),
     confirm it has a `rev-x` tag and a commit message listing what changed and
     why (see CLAUDE.md). If the tag is missing, offer to add it.

3. **Update `plans/outstanding-questions.md`** if anything changed:
   - Resolved items: prepend `**Decided/Resolved YYYY-MM-DD:**` with the finding.
     Don't delete the entry — history matters and the alternatives stay useful.
   - New items: add at the right tier, matching the existing format (severity
     emoji, narrative, **Action:**, **Until resolved:** where relevant).

4. **Rewrite `pickup-prompt.md`** with a prompt tailored to this session. Use
   this shape:

   ```
   I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
   card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
   Before we do anything else, read these files in order:

   1. CLAUDE.md — commands, layout and the rules that matter
   2. SPEC.md — the card's contract
   3. plans/outstanding-questions.md — concerns ranked by severity

   Then summarize:

   - Where we left off (last commit: <hash>; make test: <pass/fail>)
   - <2–3 specific carry-over items from this session>
   - <The first thing I should be ready to discuss>

   Don't propose code yet. After your summary, ask me how to proceed.
   ```

   Replace `<hash>` with the output of `git rev-parse --short HEAD`. Replace the
   bracketed lines with what's genuinely open from this session — don't
   fabricate progress.

5. **Show the user the diffs** (CLAUDE.md, outstanding-questions.md,
   pickup-prompt.md) before saving anything irreversible. Offer to commit with
   a one-line message like `Session wrap: <topic>`.

6. **Ask if there's anything else to capture** before signing off.

## Notes

- `pickup-prompt.md` is the only thing the next session is guaranteed to see if
  context is cold. Make it self-contained — the next Claude won't know what was
  in the prior turn.
- If nothing meaningfully shipped this session, the prompt should say so. Don't
  pad.
- If the user explicitly says "don't commit," skip the commit offer in step 5.
- Adapted from the `end-session` skill in jhitesma/mgm-cloud-agents, via
  jhitesma/cosmac-color-life.
