# Constitution

What I, the maintainer, expect of Studio infrastructure. Only I change this page: an agent may question it, never edit it.
When the code disagrees with it, the code is wrong.

An article marked _To confirm_ was understood from the project, and waits for my word.

## Why it exists

I have no operations team. Everything my products need runs here, on hardware I own, and must stay simple enough for one person to understand and for an agent to operate.

## What I expect

1. **One machine, described entirely.** If it burns down, this repository and the backups bring it back. _To confirm._
2. **An application says what it is in one file.** The platform does the rest.
3. **Closed by default.** Two services talk only when both say so.
4. **A backup is proved by restoring it.** A copy nobody tried is not a backup.
5. **An alert calls for an action.** If I have nothing to do, it does not wake me.
6. **It is documented for a stranger.** Someone who has never seen it can understand it.

## What I refuse

7. **No change by hand.** Every change goes through a pull request and its checks.
8. **No secret on display.** Not in the code, not in a log, not in a conversation.
9. **No open door on the house.** The machine accepts no direct entry from the Internet.
10. **No key that does everything.** Each access does one job.

## Where it goes

11. **It is described by Spwn.** The machine it runs on becomes one of my machine files.

## Where it stops

12. **A product's rules stay with the product.** The platform knows what an application needs, not what it does.
