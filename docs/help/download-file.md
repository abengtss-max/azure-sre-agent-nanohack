# Download a file from chat

[← Challenge 6](../challenges/06-leadership-briefing.md). The agent shares files as a download link in its reply.

1. In the chat that made the file, wait for the reply to finish.
2. Select the blue download link for the PDF.
3. Open the PDF and check every page, including the timeline.
4. Download the engineering RCA the same way.

[![A chat reply with the link to the PDF](../assets/howto/download-file-chat-reply-with-a.png){ loading=lazy }](../assets/howto/download-file-chat-reply-with-a.png)

**It worked if** the PDF opens and every page is readable.

??? question "If something looks wrong"
    - The link fails: reopen the same chat and try once more. Then ask for a fresh file.
    - A copied `/api/files/` link doesn’t work on its own. Use the link in the chat.
