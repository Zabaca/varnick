// The phone-simulator scene of the page's story demo (site/src/page.html, the story section's demo), as a function of what it shows.
// The email and name typed so far, whether the welcome screen replaces the form, and the arrow's opacity (0 to 1).
export interface SceneState { email: string; name: string; welcome: boolean; arrow: number }

export const sceneSvg = (s: SceneState) => `<svg viewBox="0 0 480 290" width="100%" height="100%" aria-hidden="true" focusable="false">
            <defs><linearGradient id="wall" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#31507f"/><stop offset=".55" stop-color="#5a5aa0"/><stop offset="1" stop-color="#9a5b8f"/></linearGradient></defs>
            <rect width="480" height="290" fill="url(#wall)"/>
            <!-- the Mac's menu bar -->
            <rect width="480" height="15" style="fill:light-dark(rgba(255,255,255,.78),rgba(28,28,30,.72))"/>
            <text x="12" y="10.5" font-size="8.5" font-weight="700" font-family="system-ui,sans-serif" style="fill:light-dark(#1d1d1f,#f2f2f2)">Simulator</text>
            <text x="68" y="10.5" font-size="8.5" font-family="system-ui,sans-serif" style="fill:light-dark(#1d1d1f,#f2f2f2)" xml:space="preserve">File    Edit    View    Device    Debug    Window    Help</text>
            <text x="468" y="10.5" text-anchor="end" font-size="8.5" font-family="system-ui,sans-serif" style="fill:light-dark(#1d1d1f,#f2f2f2)">Tue 14:02</text>
            <!-- a code editor window behind -->
            <rect x="24" y="30" width="270" height="206" rx="9" fill="#1e1f24" stroke="rgba(0,0,0,.45)"/>
            <rect x="24" y="30" width="270" height="24" rx="9" fill="#2a2b31"/><rect x="24" y="44" width="270" height="10" fill="#2a2b31"/>
            <circle cx="38" cy="42" r="4" fill="#ff5f57"/><circle cx="51" cy="42" r="4" fill="#febc2e"/><circle cx="64" cy="42" r="4" fill="#28c840"/>
            <text x="159" y="45.5" text-anchor="middle" font-size="9" font-family="system-ui,sans-serif" fill="#b9bbc4">SignUpView.swift</text>
            <rect x="40" y="70" width="60" height="5" rx="2.5" fill="#c678dd" opacity=".85"/><rect x="104" y="70" width="90" height="5" rx="2.5" fill="#e5c07b" opacity=".85"/><rect x="52" y="82" width="44" height="5" rx="2.5" fill="#61afef" opacity=".85"/><rect x="100" y="82" width="120" height="5" rx="2.5" fill="#abb2bf" opacity=".85"/><rect x="52" y="94" width="150" height="5" rx="2.5" fill="#abb2bf" opacity=".85"/><rect x="64" y="106" width="38" height="5" rx="2.5" fill="#c678dd" opacity=".85"/><rect x="106" y="106" width="96" height="5" rx="2.5" fill="#98c379" opacity=".85"/><rect x="64" y="118" width="128" height="5" rx="2.5" fill="#abb2bf" opacity=".85"/><rect x="52" y="130" width="24" height="5" rx="2.5" fill="#abb2bf" opacity=".85"/><rect x="52" y="148" width="70" height="5" rx="2.5" fill="#61afef" opacity=".85"/><rect x="126" y="148" width="60" height="5" rx="2.5" fill="#e5c07b" opacity=".85"/><rect x="64" y="160" width="170" height="5" rx="2.5" fill="#abb2bf" opacity=".85"/><rect x="64" y="172" width="92" height="5" rx="2.5" fill="#98c379" opacity=".85"/><rect x="52" y="184" width="24" height="5" rx="2.5" fill="#abb2bf" opacity=".85"/><rect x="40" y="196" width="18" height="5" rx="2.5" fill="#abb2bf" opacity=".85"/><rect x="40" y="214" width="110" height="5" rx="2.5" fill="#5c6370" opacity=".85"/>
            <!-- the phone simulator in front -->
            <rect x="304" y="26" width="132" height="232" rx="24" fill="#0d0d0f" stroke="#3a3a3f" stroke-width="1.5"/>
            <rect x="310" y="32" width="120" height="220" rx="19" fill="#fbfbfd"/>
            <rect x="351" y="38" width="38" height="10" rx="5" fill="#0d0d0f"/>
            <text x="322" y="76" font-size="13" font-weight="700" font-family="system-ui,sans-serif" fill="#1d1d1f">Create account</text>
            <text x="322" y="96" font-size="7.5" font-family="system-ui,sans-serif" fill="#6b6b70">Email</text>
            <rect x="322" y="100" width="96" height="20" rx="5" fill="#fff" stroke="#c9c9cf"/>
            <text x="327" y="113" font-size="6.8" font-family="system-ui,sans-serif" fill="#1d1d1f">${s.email}</text>
            <text x="322" y="136" font-size="7.5" font-family="system-ui,sans-serif" fill="#6b6b70">Name</text>
            <rect x="322" y="140" width="96" height="20" rx="5" fill="#fff" stroke="#c9c9cf"/>
            <text x="327" y="153" font-size="6.8" font-family="system-ui,sans-serif" fill="#1d1d1f">${s.name}</text>
            <rect x="322" y="178" width="96" height="24" rx="12" fill="#0a64d8"/><text x="370" y="193.5" text-anchor="middle" font-size="9.5" font-weight="600" font-family="system-ui,sans-serif" fill="#fff">Continue</text>
            <rect x="350" y="242" width="40" height="3" rx="1.5" fill="#1d1d1f"/>
            <!-- the Dock -->
            <rect x="160" y="262" width="160" height="24" rx="8" style="fill:light-dark(rgba(255,255,255,.4),rgba(40,40,44,.55))" stroke="rgba(255,255,255,.25)"/>
            <rect x="168" y="266" width="16" height="16" rx="4.5" fill="#3b82f6"/><rect x="189" y="266" width="16" height="16" rx="4.5" fill="#f59e0b"/><rect x="210" y="266" width="16" height="16" rx="4.5" fill="#10b981"/><rect x="231" y="266" width="16" height="16" rx="4.5" fill="#ef4444"/><rect x="252" y="266" width="16" height="16" rx="4.5" fill="#8b5cf6"/><rect x="273" y="266" width="16" height="16" rx="4.5" fill="#e8896a"/><rect x="294" y="266" width="16" height="16" rx="4.5" fill="#64748b"/>
            <g style="display:${s.welcome ? "" : "none"}"><rect x="312" y="56" width="116" height="180" fill="#fbfbfd"/><circle cx="370" cy="118" r="17" fill="#1f9d55"/><path d="M362 118 L368 124 L379 112" fill="none" stroke="#fff" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"/><text x="370" y="162" text-anchor="middle" font-size="13" font-weight="700" font-family="system-ui,sans-serif" fill="#1d1d1f">Welcome, Sam</text><text x="370" y="178" text-anchor="middle" font-size="7.5" font-family="system-ui,sans-serif" fill="#6b6b70">Your account is ready.</text></g>
            <g style="opacity:${s.arrow}">
            <!-- computer use shows its arrow on the target for a second before it acts (ArrowOverlay.swift): white edge under crimson ring, shaft and head, then the sign -->
            <rect x="315" y="171" width="110" height="38" rx="10" fill="none" stroke="#fff" stroke-width="6"/>
            <path d="M268 160 C282 160 294 168 304 180" fill="none" stroke="#fff" stroke-width="6" stroke-linecap="round"/>
            <path d="M314 190 L299.2 185 L309 175.2 Z" fill="#fff" stroke="#fff" stroke-width="5" stroke-linejoin="round"/>
            <rect x="315" y="171" width="110" height="38" rx="10" fill="none" stroke="#ec2a4d" stroke-width="3"/>
            <path d="M268 160 C282 160 294 168 304 180" fill="none" stroke="#ec2a4d" stroke-width="3" stroke-linecap="round"/>
            <path d="M314 190 L299.2 185 L309 175.2 Z" fill="#ec2a4d" stroke="#ec2a4d" stroke-width="2.5" stroke-linejoin="round"/>
            <rect x="172" y="144" width="98" height="30" rx="8" fill="#ec2a4d" stroke="#fff" stroke-width="2"/>
            <text x="221" y="164" text-anchor="middle" font-size="13" font-weight="700" font-family="system-ui,sans-serif" fill="#fff">Continue</text>
            </g>
</svg>`
