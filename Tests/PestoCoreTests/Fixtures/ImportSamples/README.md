# Import samples

Libraries written by real copies of other clipboard apps, for `ImportSampleLibraryTests`. The folder name is the app and the version that wrote it. `paste-4` holds the six layouts Paste used before version 5, built by hand from its data models.

Every clip in them is invented. Before a library is added here:

- delete the clips the app put there itself, and every row about a device, an account or a sync
- keep only the tables the reader opens, without previews, icons, bookmarks or change history
- strip the color profile and the metadata from pictures
- `VACUUM` the database and leave its `-wal` and `-shm` files out
- run `strings` over the result and look for names, addresses and serial numbers
