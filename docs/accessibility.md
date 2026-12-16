# Accessibility

TeleSub targets WCAG 2.1 level AA. This page records what is checked
automatically, what was reviewed by hand, and what is known to be missing.

## Automated checks

`frontend/tests/e2e/a11y.spec.ts` runs [axe-core](https://github.com/dequelabs/axe-core)
(tags `wcag2a`, `wcag2aa`, `wcag21a`, `wcag21aa`) against the login page, every
staff page and every customer page of the demo data set. The suite fails on any
violation. Automated rules find only part of the problems that exist (contrast,
names, roles, labels, landmarks, list and table structure), so they complement
the review below, they do not replace it.

Problems the first axe run found and that were fixed in 1.0.0:

| Rule | Where | Fix |
|---|---|---|
| `color-contrast` | "Em aberto" / "Agendada" chips (MUI `info`), "Arquivar" buttons (MUI `warning`) | Darker `info` (#01579B) and `warning` (#B45309) in `src/theme.ts`; both reach at least 4.5:1 |
| `label-content-name-mismatch` | Notification bell | The accessible name now starts with the visible count: "6 notificações não lidas" |
| `list` | Notification list | Each button is wrapped in a list item |

## Manual review

- Keyboard: every action is reachable with Tab, and dialogs trap focus and
  return it on close (MUI `Dialog`). A "Pular para o conteúdo" link is the first
  focusable element of the authenticated layout.
- Forms: every field has a visible label; server validation errors appear in the
  field's helper text, and the general error is in an `Alert`.
- Loading and quote updates are announced with `role="status"` and
  `aria-live="polite"`.
- The current menu entry carries `aria-current="page"`.
- Layout is checked on a phone (Pixel 7, 412 px), a tablet (820 px) and a
  desktop profile by `tests/e2e/responsive.spec.ts`.
- Charts on the dashboard are plain bars whose values are also printed as text.

## Known limitations

- No test with real screen readers (NVDA, VoiceOver) was done for 1.0.0.
- Date fields use the browser's native date input, whose accessibility depends
  on the browser.
- The generated PDF invoices are not tagged PDFs.
