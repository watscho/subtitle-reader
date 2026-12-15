# Working on Subtitle Reader

Start with the [project status](docs/progress.md) for the verified build, current branch, open question and next step. The [documentation index](docs/README.md) points to the implementation, tests and measurements.

## During development

- Write project documentation, including this file, in English. Preserve original subtitle text, speaker labels and OCR output when they serve as test evidence.
- Run `git status --short --branch` to check the branch and local changes. The working directory may contain the user's recordings, voice samples and OCR annotations.
- Use `main` for requested commits and pushes to GitHub. Create another branch only at the user's explicit request.
- Recognition and speech playback run on the Mac. Test interface changes in English and Russian. For profile changes, also load settings saved by an earlier build.
- Reproduce an issue with a check that exercises the affected component. For changes to capture, dialogue routing or window behavior, verify the scenario through the app's interface.
- After changing the app, run `./package.sh` to update `build/Subtitle Reader.dmg`. Remove temporary packaging files and obsolete copies of the installer.
- When using Codex with RTK installed, follow the local instructions in `~/.codex/RTK.md`.

## Handoff

Update [project status](docs/progress.md) when the task changes state. Record what works, how it was verified and what remains. If work stops early, record the last successful check and the specific blocker. For a new local build, read the version and build number from the finished app's `Info.plist`.

Put detailed measurements in the report for the relevant feature and link to it from the status page. Add an `Unreleased` section to the [changelog](CHANGELOG.md) with the first user-visible change after a release. At publication, replace that heading with the linked version and release date. Omit empty sections.
