# Download a file from chat

[← Challenge 6](../challenges/06-leadership-briefing.md). The agent shares files as buttons, not links.

1. In the chat that made the file, wait for the reply to finish.
2. Select the button with the PDF’s file name.
3. Open the PDF and check every page, including the timeline.
4. Download the engineering RCA the same way.

<!-- SCREENSHOT NEEDED: a chat reply with a PDF file button. Save it as docs/assets/howto/download-file-chat-reply-with-a.png, then remove the comment markers from the next line. -->
<!-- ![A chat reply with a PDF file button](../assets/howto/download-file-chat-reply-with-a.png){ loading=lazy } -->

**It worked if** the PDF opens and every page is readable.

??? question "If something looks wrong"
    - The button fails: reopen the same chat and try once more. Then ask for a fresh file.
    - A copied `/api/files/` link doesn’t work on its own. Use the button.
