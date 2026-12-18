# PlanForge — iOS Twin Build Record (2026-12-18)

- **Repo:** https://github.com/merg357/planforge-ios (PUBLIC)
- **Bundle ID:** com.mergifystudios.planforge · **Name:** PlanForge Emergency Plan Cards
- **Price:** USD 0.99 paid upfront, NO IAP (matches the Play paid model).
- **Base:** Capacitor 7 + SPM clone of the CardForge iOS shell; web core
  byte-identical (SHA-256 verified) with the Play app's bundled asset.
- **Native bridge:** PlanForgeBridgePlugin (AndroidBridge incl. openUrl +
  ReviewBridge→SKStoreReviewController + ForgeBridge exact-size and
  multi-page PDF via UIGraphicsPDFRenderer; NO purchase code).
- **Icons:** launch icon from the Play master; Alt1 challenger; Alt2 symbol
  on the app's dark canvas.
- **CI:** `.github/workflows/ios.yml` — compile-proof mode on push
  (unsigned archive, no secrets). **Run 50362484547 — completed /
  SUCCESS** (GitHub Actions API read-back 2026-12-18).
- **ASC state:** not submitted. Submission stays gated on the standing ASC
  web-declarations pass (App Privacy etc.) with the rest of the port queue.
