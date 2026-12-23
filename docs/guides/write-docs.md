# Write docs

Write a page here without giving the machine away, and without breaking the alert catalogue.

How to write, from the first line to the length of a page, is the same in all our repositories:
read [Write a page people finish](https://github.com/jterrazz/package-documentation/blob/main/docs/guides/write-docs.md)
first. This guide adds what is particular to this repository.

## Never print what helps an attacker

This repository is public and describes a machine that runs. A page is copied within minutes, so
deleting a line later does not take it back.

| Never print | Write instead |
| --- | --- |
| A private address | what it is: "the pod network's own gateway" |
| An account name or an e-mail address | the role: "the maintainer", "CI's account" |
| Where a key is kept | that a key is needed, and which command reads it |
| A weak point that is still open | the limit, without the way in: "one copy, not offsite yet" |

The left column belongs in the private repository. `make check-secrets` catches a credential, but
no check recognises a weak point. Read your page once as a stranger who wants in.

Examples use invented names, such as `example-api`, and invented data.

## Write an alert entry the generator can read

Each rule and each check has one entry, under `## Alerts` in the README of the unit that owns it.
The Slack message of a rule links to it, so it is read on a phone, in the middle of a problem.

```markdown
### host-export-missed

Why: a night without an export means a loss tomorrow costs two days of data, and
the timer fails silently.

Respond: read the export's journal on the node and run it by hand. Recovery is the
last-run panel advancing.
```

`tools/generate/alerts-reference.py` reads these entries to build the catalogue, and refuses one
that breaks its shape:

- **The heading is the exact name** of the rule or check. It is also the link's address, so a
  reworded heading sends the reader nowhere.
- **One paragraph starts with `Why:`**, in 300 characters at most and without a `|`, because it
  becomes one cell of a table.
- **One paragraph starts with `Respond:`**. It gives the first thing to do, then what shows that it
  is over.
- **An entry without its rule or check is refused**, since no message leads to it.

Print the catalogue with `make -s generate VIEW=alerts`. It is never written to a page.

## Keep pictures in one folder

Pictures and the logo live in `docs/_assets/`. The logo is `logo.svg`, and only the root README
shows it.

- **A picture is a pair**, `<name>-light.webp` and `<name>-dark.webp`, shown through one
  `<picture>`. Copy the one at the top of [Release](release.md).
- **An animated picture also has a still pair**, `<name>-still-light.webp` and
  `<name>-still-dark.webp`, for readers who asked their device for less motion. The root README
  shows how.

## Check it

```bash
make check-docs      # layout, prose and links
make check-alerts    # the alert rules, and every Why: and Respond:
make check-secrets   # no credential in the files
```

Each one ends without an error. Then run every command of your page, and read it on a phone.

## Next

- [Add an alert](add-an-alert.md): decide whether a failure deserves a message, then write it.
- [Develop](develop.md#writing-documentation): when a page should exist at all.
