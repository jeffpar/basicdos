# CLAUDE

[CLAUDE.BAS](CLAUDE.BAS) asks Claude a question, through a gateway on COM2, and displays the answer:

    CLAUDE [/N] [question]

With no question, it prompts for questions until an empty line, and `/N` starts a new conversation.  If a modem answers on COM2 (as on the demo pages), CLAUDE dials the gateway (555-0101) first; on the demo pages, the page itself is the gateway, which calls Claude's API from your browser with your own API key.  See [CLAUDE](../../../docs/bdman/cmd/external/claude/) in the BASIC-DOS manual for the details, including how to give the page your key.
