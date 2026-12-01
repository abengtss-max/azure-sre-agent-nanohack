# Download a file from chat

[← Challenge 6](../challenges/06-leadership-briefing.md). The agent shares files as a download link in its reply.

1. In the chat that made the file, wait for the reply to finish.
2. Select the blue link for the leadership deck. It saves a `.pptx` file.
3. Open it in PowerPoint and check every slide, including the speaker notes.
4. Select the link for the engineering RCA and save it the same way.

[![A chat reply with download links for the deck and the RCA](../assets/howto/download-file-chat-reply-with-a.png){ loading=lazy }](../assets/howto/download-file-chat-reply-with-a.png)

**It worked if** the deck opens in PowerPoint and the RCA opens as a separate file.

??? question "If something looks wrong"
    - The link fails: reopen the same chat and try once more. Then ask for a fresh file.
    - A copied `/api/files/` link doesn’t work on its own. Use the link in the chat.
