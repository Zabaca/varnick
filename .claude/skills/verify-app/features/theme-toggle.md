# Theme toggle

In the footer, `.theme[role=group]` holds three buttons, `[data-theme-set="light"|"dark"|"auto"]`. The inline script sets `html[data-theme]` (and removes it for auto, so the system setting applies), sets `aria-pressed` on the chosen button, and keeps the choice in `localStorage["varnick-theme"]`. A `?theme=` query overrides the stored choice on load.

Drive check: clicking dark, light, then auto gives `data-theme` values dark, light and none, `aria-pressed="true"` on the clicked button each time, and the stored value is recorded.
