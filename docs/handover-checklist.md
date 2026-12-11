# Handover checklist — steps that are delivery work, not code

Two items from the Wix teardown are things we do **for each client at onboarding**, not features in the
codebase. They stay here so they are not lost between builds.

## 1. Google Business Profile
- Create (or claim) the client's Google Business Profile with the shop's real name, category, phone,
  address and hours.
- Link the shop URL (the `readysites-eg.pages.dev/<handle>` page or their own domain once it exists).
- Add the same photos the shop page uses, so the listing and the page match.
- Do this **after** the shop is live and indexable; a profile pointing at an unfinished page is worse
  than none.

## 2. No Ready-Sites branding on a paid client's shop
- A client's shop page must carry **their** name and logo only. No "مدعوم بـ" line, no Ready-Sites
  footer, no Ready-Sites favicon or title suffix.
- The only exception is the demo/ownerless template shops (`is_demo = true`), which already carry the
  demo banner and are `noindex`.
- Check before handover: page `<title>`, footer, favicon, and the WhatsApp message templates.
