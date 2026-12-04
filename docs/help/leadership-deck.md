# Check your leadership deck

[← Challenge 6](../challenges/06-leadership-briefing.md#steps). Leadership isn't technical. The deck says what happened and what they need to decide.

| Slide | Leadership question | It shows |
|---|---|---|
| 1 | What happened? | Passenger impact, scope and duration |
| 2 | Are we stable now? | Status in traffic lights and how recovery was checked |
| 3 | Why did it happen? | Symptom, root cause, recovery and permanent fix, in plain words |
| 4 | How did we recover? | A simple timeline of the key moments |
| 5 | Could it happen again? | Remaining risk, evidence gaps and what we watch |
| 6 | What happens next? | Actions with a proposed owner, date and status, and the decision needed, or **For information only** |

1. Open the deck in PowerPoint. Check it has six slides or fewer.
2. Read only the titles. Check they tell the story on their own.
3. Check no slide has a command, a Kubernetes term or a raw log.
4. Check no slide has a placeholder. Anything not measured is said once, in words.
5. Check the technical evidence is in the speaker notes.
6. Open the RCA. Check it holds the remediation steps, verification, rollback and evidence the deck leaves out.

If you compare Challenge 2 and Challenge 5 times, label them one sample from one team, not a benchmark.

**It worked if** a leadership reader could act on the deck without asking what a pod is.

??? question "If something looks wrong"
    - The deck is too long or too technical: ask the agent to cut it and move the detail to the speaker notes.
    - A number you can't trace appears: ask where it came from. Anything without a source comes out, or is stated as not measured.
    - There is no file: stay in your Sev1 thread and ask again. [Download files](download-file.md)
