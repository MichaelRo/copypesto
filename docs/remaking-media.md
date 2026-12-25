# Remaking the pictures and films

Any change to a screen can make a picture or a film out of date. Nothing here needs a new design round: each line is one command that records the current app again.

"Site" is the website's repository, `copypesto-website`. Quit Pesto before you record, and leave the Mac alone while it runs.

| What | Command | Where |
|---|---|---|
| Pictures in the README, the guide and on the website | `make pictures` | here ([pictures.md](pictures.md)) |
| App Store pictures, artwork and previews, share pictures, and the website's short videos | `video/pictures/make.sh all record` | site |
| Only one of those: `photos`, `store`, `artwork`, `previews`, `share` or `web` | `video/pictures/make.sh web record` | site |
| The film, wide | `video/film/make-film.sh <new folder> record` | site |
| The film for phones, from the same recordings | `video/film/make-film.sh <new folder> phone` | site |
| The Silence, the short loop for feeds | `video/film/make-film.sh <new folder> record silence` | site |
| Put a finished film on the website | `npm run film:publish -- <folder>/post` | site |

Without `record`, a command uses the last recordings: use that when only the design changed.

Each folder's README says what it needs and how long it takes. The film takes about two hours and records from a separate copy of this repository.

At a release, run `/fact-check-docs`, then `/pesto-qa`, then the lines above that the release changed.
