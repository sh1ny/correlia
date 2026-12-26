# Visual review

The built console was compared with the approved drawing on 2026-12-26 in headless Chrome 157.0.8103.78, at commit `4bb568e7`. There are 92 pairs: every approved state for a team member and an admin, light and dark, at 1,440 and 390 pixels, and the mixed links also at 1,001, 1,050 and 1,100 pixels. The pictures stay outside the repository, like the drawing. A test page supplied the people and incidents of the drawing, not a server.

On 2026-12-26 the owner was asked about the five remaining differences by name and answered "Yes, accept all five (recommended)":

1. On a phone, alerts in an open incident are up to 4 pixels taller.
2. On a computer, the Joined time is darker for an alert that cleared, moved or left.
3. On a phone, the outlined severity bars look lighter.
4. Letters look slightly finer, and on a computer the rows below an open incident sit one pixel higher.
5. The row count says 12 or 20 instead of 500, because the test page has only the rows of the drawing.

The answer covers these five only. Any other visible difference needs a new question. No real screen reader was used.
