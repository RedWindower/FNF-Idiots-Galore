Gallery entries
==============
Put PNG images and MP4 videos in this folder. Videos play inside the preview
panel on desktop C++ builds. Press ACCEPT to play/stop; browsing or exiting
also stops playback. Existing PNG files work without any metadata.

Mod galleries use mods/images/gallery or mods/<mod name>/images/gallery.

For a title and artist credit, add a JSON file with the same basename beside
the media file. For example, sketch.png or sketch.mp4 uses sketch.json:

{
  "title": "Character concept art",
  "artist": "Artist name"
}

Both fields are optional strings. Use the artist field for multiple creators
or specific roles, for example "Sketch: Alex; Colours: Sam".
Files sharing a basename share the same credits JSON.
Malformed JSON is reported in the gallery and the engine log.
