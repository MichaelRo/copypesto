# Remaking the pictures and films

Any change to a screen can make a picture or a film out of date. Nothing here needs a new design round: each line is one command that records the current app again.

"Site" is the website's repository, `copypesto-website`. Quit Pesto before you record, and leave the Mac alone while it runs.

| What | Command | Where |
|---|---|---|
| Pictures in the README, the guide and on the website | `make pictures` | here ([pictures.md](pictures.md)) |
| App Store pictures, artwork, moving header and previews, share pictures, and the website's short videos | `video/pictures/make.sh all record` | site |
| Only one of those: `store`, `previews`, `share` or `web` | `video/pictures/make.sh web record` | site |
| The parts that need no recording of their own: `photos`, `artwork` or `motion`, the moving App Store header | `video/pictures/make.sh motion` | site |
| The film, wide | `video/film/make-film.sh <new folder> record` | site |
| The film for phones, from the same recordings | `video/film/make-film.sh <new folder> phone` | site |
| The Silence, the short loop for feeds | `video/film/make-film.sh <new folder> record silence` | site |
| Put a finished film on the website | `npm run film:publish -- video/film/cook/final/post` | site |

`<new folder>` is a new name in `video/film/cook/final`, such as `video/film/cook/final/film-4-4k`. The files to post go to `post` beside it.

Without `record`, a command uses the last recordings: use that when only the design changed.

Each folder's README says what it needs and how long it takes. The film takes about two hours and records from a separate copy of this repository.

At a release, run `/fact-check-docs`, then `/pesto-qa`, then the lines above that the release changed.
