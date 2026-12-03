# Contributing

Thanks for helping. Bug reports from musicians are as useful as code.

## Where things live

- `app/`: the macOS app, its helper, `scripts/sort-plugins.sh` and the Swift tests
- `web/`: the landing page
- `docs/`: screenshots and the icon

The layers inside `app/Sources`, and which files belong to which part of the product, are described in
[ARCHITECTURE.md](ARCHITECTURE.md). A new Swift file goes to the layer that fits it (a view to
`Views/<area>/`, an observed `ObservableObject` to `ViewModels/`, plain data to `Models/`, code that touches
the disk, another process or FL Studio to `Services/<area>/`). File names must be unique across folders, and
a file the helper needs also goes into `HELPER_SOURCES` in `app/build.sh`.

## Branches

Open pull requests against `develop`. A release is a pull request from `develop` to `main`, plus a tag.

## Before you open a pull request

```bash
# app/
swift test

# web/
npm ci
npx playwright install chromium firefox webkit   # once, for test:browser
npm test
npm run test:browser
```

Run the part you changed. The app needs only the Command Line Tools, the site needs Node 22.

Tests must never touch `/Library/Audio/Plug-Ins` or FL Studio's database. Run the script against
a temporary tree through `PLUGIN_SORT_ROOT`, as the existing tests do.

## A good first contribution

Add a developer to the display names in [`app/scripts/sort-plugins.sh`](app/scripts/sort-plugins.sh),
so their plugins land in a properly named folder.

## Security

Please don't report vulnerabilities in public issues. See [SECURITY.md](SECURITY.md).
