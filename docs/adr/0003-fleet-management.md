# ADR 0003: Replace servers instead of changing them

- **Status:** accepted
- **Date:** 2027-01-01

## Context

Some parts of a system run on plain servers, not in Kubernetes. We made the same change to nginx on two servers in
two ways, and measured both:

- **Changing them** (mutable): Ansible connects to the running servers and edits them.
- **Replacing them** (immutable): Packer builds a new image with the change inside, and new servers take over.

| | Changing, with Ansible | Replacing, with an image |
|---|---|---|
| Time for the change | 6 s | 30 s to build, less than 1 s to swap |
| Time to undo it | 6 s, by running the old version | Less than 1 s, because the old image still exists |
| If the change is wrong | Servers changed so far are broken. A check before the reload refused our broken file | The running servers are not touched until the swap |
| Are all servers the same? | Only if nobody edits one by hand. We did, and found it with `--check --diff` | Yes, all start from one image |
| What is needed | SSH access to every server | Somewhere to keep images (ours has 193 MB), and a way to swap |

## Decision

We replace servers. Ansible still describes what belongs on a server, but it runs while the image is built, not on
servers with users on them.

## Consequences

Good:

- Undoing is the same step as releasing, only with the older image. It has been practised with every release.
- Nobody needs SSH access to production, so there is no key for it that could be stolen.

Bad:

- A change of one line takes five times as long as with Ansible.
- Anything stored on the server is gone after the swap. Logs and data must live somewhere else.
- Images get old. They have to be built again regularly, even without a change, to receive security updates.

## When we would decide differently

For a few servers that hold data, such as a database on its own machine, changing them carefully is better than
replacing them. The same is true for hardware that can't be replaced by software, such as a switch.
