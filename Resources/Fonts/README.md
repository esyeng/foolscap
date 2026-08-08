# Bundled fonts

Anything dropped in this folder is copied into the app bundle and registered
with macOS automatically at launch, via `ATSApplicationFontsPath` in
`Info.plist`. Nothing needs to be installed on the user's machine.

## Courier Prime

Foolscap looks for these typefaces in order, and uses the first one it finds:

1. Courier Prime
2. Courier Final Draft
3. Courier New
4. Courier

Courier New ships with macOS, so Foolscap works without any of this. But its
metrics differ slightly from Courier Prime, which means the same script can
paginate differently on two machines — a problem for a tool whose whole promise
is that one page is roughly one minute of screen time.

Courier Prime is the screenwriting standard, is designed for exactly this, and
is licensed under the SIL Open Font License, which permits bundling.

To bundle it:

1. Download the release from https://github.com/quoteunquoteapps/CourierPrime
2. Copy these four files into this folder:
   - `CourierPrime-Regular.ttf`
   - `CourierPrime-Bold.ttf`
   - `CourierPrime-Italic.ttf`
   - `CourierPrime-BoldItalic.ttf`
3. Copy the font's `OFL.txt` in here too — the licence requires it to travel
   with the font.
4. Run `./build.sh`. It will report how many font files it bundled.

The build works fine with this folder empty; it just prints a note saying pages
will use Courier New.
