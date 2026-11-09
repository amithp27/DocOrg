# DocWallet original design preview

16 October 2026. **Design-only fictional artifacts, not a product application.** No real encryption, storage, files, OCR, biometrics, identity verification, clipboard, account sign-in, cloud integration, email, export, sharing or payment is implemented. All state is temporary and disappears when the page is reopened. Use only deliberately invalid sample text in the editable review fields.

Open [galleryboard.html](galleryboard.html) directly in a browser for eight framed screen studies, or [index.html](index.html) for the click-through. Both work from local files without a server, installation, account or network connection. JavaScript must be enabled for the click-through and embedded screens. The gallery uses local iframes; browser file-access settings may affect embedding, in which case open each screen directly.

| Screen | Relative URL |
| --- | --- |
| Wallet | `index.html?screen=wallet` |
| Identity | `index.html?screen=identity` |
| Trips | `index.html?screen=trips` |
| Trip detail | `index.html?screen=trip` |
| Add/review | `index.html?screen=review` |
| Share one copy | `index.html?screen=share` |
| Share selected IDs/email review | `index.html?screen=share&mode=bulk` |
| Settings | `index.html?screen=settings` |
| Private profile | `index.html?screen=profile` |

Add `&embed=1` to any screen URL to hide the desktop rail/study notes and show a 390×844 phone canvas plus the persistent demo caption. At narrow widths the phone adapts to the viewport; screen content scrolls independently above the Wallet/Trips/Settings tabs. The desktop rail exposes all eight samples. Identity also accepts `&template=aadhaar`, `pan` or `licence`; its in-screen template controls are equivalent.

## Interaction review

1. Wallet: search the fictional names/tags, change filters, open all four identity templates, open Kyoto and the reference-only payment-card description. **Share IDs** opens the fixed four-ID selection.
2. Identity: reveal the source or one field through a clearly simulated local-presence dialog; verify 30-second concealment, immediate concealment after background, separate field copy, and source-side changes. Copy only shows “Copy simulated · clipboard unchanged.”
3. Trip: initial state is 3 of 4 originals offline on this device. The passport is a reused, device-only link; it never becomes a cloud item. The offline button changes only the drawing/state, with an honest simulation message. The second Trips card is a static companion study and explains this when opened.
4. Review: correct `DEMO-PASSPORT-OOO1`, acknowledge source review, save the temporary preview, or skip to manual entry. No OCR or real-file input exists. A review does not imply issuer verification.
5. Share: masked and original illustrations are distinct. Original selection asks for simulated local presence and re-hides after 30 seconds or background. Prepare reveals mock Share/Email/Save controls. Email review uses only `design-recipient@sample.invalid`; it opens no composer, server request or `mailto:` URL. The bulk drawing represents four one-page copies, not complete multi-page IDs. The proposed ten-attachment/6 MiB preflight is described, but no attachment bytes are measured. No file is generated or sanitized.
6. Settings: local use without login, Google/Apple-only account choices, separate optional Drive consent, private profile, storage legend and recovery mock. No provider callback or credentials exist.
7. Profile: default **Alex Example**; the invalid sample email `demo@sample.invalid` starts concealed. Its reveal/copy use the same simulated presence and foreground lease behavior as ID fields. Edit toggles only two fixed demo display names. Profile, account provider and ID fields stay separate.
8. Keyboard: Tab through controls; visible focus, labeled inputs/buttons, native modal-dialog focus containment, Escape and focus return. Use a narrow viewport, enlarged text and Reduced Motion. Feedback uses a live status region without echoing sensitive values.

## Design and evidence boundaries

Original paper/ink/teal composition, CSS, simple vector illustrations and icons; system fonts only. No competitor assets, real photos, government emblems, MRZ, scannable QR/barcodes, valid identity numbers, full payment PAN/card images or CVV/PIN fields. “Last four: DEMO” is intentionally invalid. The source graphic is a generic silhouette, not a stored original hidden by CSS blur. Masked share is a drawing, not a redaction implementation.

Sensitive fictional strings are present in JavaScript source because this is an inspectable design artifact. Concealment in this preview is visual interaction only; it proves no security boundary. No localStorage/IndexedDB/cookies/service worker, external requests, clipboard APIs, file input, mail links, OS share APIs, downloads, payments or authentication SDKs are used. CSP disallows network connections and form submission. The browser's ordinary local-file/cache behavior remains outside this assertion.

Prototype limitations: no cross-screen state persistence; fixed fictional trip/selection; typed review text must remain fictional; no real desktop/native app; simplified system chrome; no OS-level screenshot prevention. A browser render is not native performance/a11y/privacy/user-comprehension acceptance. No browser/tool was installed and no native tests were run.

## Source checks completed

On 2026-10-16, Python HTML parsing confirmed local asset references and eight titled gallery frames. A bounded source check found none of the listed network/storage/clipboard/share/file-input API calls. A separate agent's source review found document-context, storage-copy, focus, review-state and target-size defects; those were patched and the focused readback passed. These are static checks, not accessibility conformance or a complete security audit.

## Browser fixture checks

[check_preview.py](../../tools/check_preview.py) uses Python's standard library and an already installed Firefox. From the project root:

```sh
python3 docs/tools/check_preview.py --browser /Applications/Firefox.app/Contents/MacOS/firefox
```

`--browser` is optional when Firefox is discoverable. `--samples` and `--out` support another checkout/output directory. `--skip-expiry` explicitly marks the real 30-second assertion unrun. No geckodriver, package installation or server is required. The script creates fresh temporary profiles, drives only local files through loopback Marionette, blocks page-level external handoffs, and closes its owned Firefox roots/process groups before deleting the profiles.

Actual counts, UTC recording time, Asia/Kolkata date, methods and source hashes are in [JSON evidence](renders/render-evidence.json) and the [readable assertion ledger](renders/preview-evidence.md). [Gallery render](renders/screen-collection.png) and individual screen renders settle for 0.35 seconds after navigation, beyond the 160 ms arrival animation. Additional states show a revealed fictional source, prepared share and mock email review.

The final 2026-10-16 Firefox 158.0 run recorded **90 passed, 0 failed, 0 unrun named assertions**; the actual foreground reveal expired after 30.31 seconds of polling. Both fresh browser roots/process groups stopped and temporary profiles were removed. No package or browser was installed. A focused source review corrected failure-path cleanup reporting and removed raw exception strings; final evidence contains no session UUID, process ID or temporary profile path.

The checks use real WebDriver element clicks and keyboard actions, explicitly identified DOM input events, a real foreground expiry wait, and synthetic window blur. Layout checks use actual 320/390 CSS-pixel iframe viewports and a wide desktop. Reduced Motion uses a separate fresh Firefox preference. API spies/resource timing are not process-wide packet capture; synthetic blur is not OS backgrounding, capture detection or user presence. Keyboard checks are bounded; screen readers, large text, native controls, novice comprehension, encryption, actual redaction and real OS clipboard/mail/share behavior remain unrun. Automated assertions do not establish pixel-perfect design or accessibility conformance.
