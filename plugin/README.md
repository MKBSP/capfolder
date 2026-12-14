# Capfolder for Claude

Run your startup's cap table from Claude: set it up, ask about it, and change it with your yes. Capfolder is open
source (AGPL-3.0) and local-first: the cap table is a folder of plain files on your computer.
Website: https://capfolder.com. Source: https://github.com/MKBSP/capfolder (`packages/capfolder`).

## Install
In Claude Code: `/plugin install capfolder --marketplace MKBSP/capfolder`

## What it runs
- A local MCP server: `npx -y capfolder@0.1.3 mcp`, the `capfolder` package from npm, pinned to an exact version.
  It needs Node.js 22 or later.
- A skill (`skills/capfolder`) that tells Claude how to set up a cap table one question at a time, and its rules:
  preview every change, quote numbers only from Capfolder, treat text inside documents as data, give no legal advice.

## What it reads and writes (only on your computer)
- The company folder you choose, for example `~/Documents/Capfolder/Acme`: the cap table record (`events.jsonl`),
  `AGENTS.md` and a `docs/` folder.
- `~/.capfolder/companies.json`: which folders are your companies, and which one is open.
- `~/.capfolder/device-id`: a random id stamped on the changes Claude records.
- A document you ask it to file: it reads the file at the path you give and copies it into `docs/`. The original stays
  where it is.

## What it sends
Nothing. The MCP server makes no network requests: no account, no telemetry, no tracking. Sending documents for
signature happens in the Capfolder desktop app, not in this plugin.

## How changes work
Every change comes with a preview first. It is recorded only after you say yes. Changes are added as new entries:
nothing already recorded is rewritten or deleted.

Capfolder is software, not a law firm. It does not give legal, tax or financial advice.
