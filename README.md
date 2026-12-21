# Swipe Gallery iOS

Swipe Gallery is an iPhone app for reviewing photos and videos from Apple Photos. The app source and build instructions are on [`build/swipe-gallery-ios`](https://github.com/Diddian/Swipe-Gallery-iOS/tree/build/swipe-gallery-ios). This default branch does not contain the Xcode project.

## Get an iPhone test build

**On a Mac with Xcode 26.3 selected**, run:

```bash
git clone --branch build/swipe-gallery-ios https://github.com/Diddian/Swipe-Gallery-iOS.git
cd Swipe-Gallery-iOS
bash scripts/build-ipa.sh "$HOME/Desktop/Swipe Gallery Build"
```

Look in **Swipe Gallery Build** on the Desktop for `Swipe-Gallery-iOS.ipa` and `Swipe-Gallery-iOS.ipa.sha256`. To verify the download or local output, keep both files together and run `shasum -a 256 -c Swipe-Gallery-iOS.ipa.sha256` from that folder.

**On GitHub**, open [Build Swipe Gallery IPA](https://github.com/Diddian/Swipe-Gallery-iOS/actions/workflows/ipa.yml?query=branch%3Abuild%2Fswipe-gallery-ios), select a successful run on `build/swipe-gallery-ios`, and download the **Swipe-Gallery-iOS** artifact if it is still available. Extract the ZIP and use the `.ipa` inside, not the ZIP itself.

The IPA is unsigned. See the [app branch’s import instructions](https://github.com/Diddian/Swipe-Gallery-iOS/blob/build/swipe-gallery-ios/README.md#build-and-import) for LiveContainer. A successful package does not verify behavior on an iPhone.
