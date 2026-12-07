# forge/ — what Forge is told of this product

[cancho-forge](https://github.com/alpibrusl/cancho-forge) runs the stages that turn a brief into checked code. This
folder is what it reads of cancho-os, kept here because it changes with the code
(the layout and its rules: cancho-forge `docs/product-folder.md`).

| file | what it holds |
|---|---|
| [`product.md`](product.md) | what cancho-os is for, what it will not do, where it goes next: decisions, with the design left in `docs/` |
| [`siblings.tsv`](siblings.tsv) | the other repositories this product's work may reach, and whether an issue may be opened in each |
| [`features.tsv`](features.tsv) | the features Forge has been asked for: name, state, where |
| `features/<name>/` | one feature: its stages (`flow.tsv`), what each stage is told (`roles/`), the brief and the measured facts (`in/`) |

Rules: nothing private is kept here (no serial number, no whole address of a board, no picture a camera took, no key);
a fact says where it came from; a design is named by its path in `docs/` and not copied; a run's own files are not kept
here. A change to this folder changes what Forge may do for cancho-os: read it as you would a change to `docs/authority.txt`.

`siblings.tsv`, a line a repository, four parts apart by a tab: a name, `<owner>/<repository>`, the relation (`needs`:
this product is built with it or carries its files; `feeds`; `beside`), and what may be done there for this product's
work (`none`; `draft`: an issue is written as a file and waits for the owner's word; `open`). Every line says `draft`
today: nothing is opened in another repository without the owner's word. `forge product issue <this checkout> <name>`
answers from it.
