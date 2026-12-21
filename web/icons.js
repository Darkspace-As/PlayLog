// Shared 24-unit original PlayLog glyph geometry (see ios/NavigationGlyph.swift).
const playlogGlyphs = {
 today:'<rect x="3" y="3" width="18" height="18" rx="5"/><path d="M7 14l3-4 3 4 4-6M7 17h10"/>',
 discover:'<path d="M12 2.8 21.2 12 12 21.2 2.8 12Z M10 10l5.7-1.7L14 14l-5.7 1.7Z"/>',
 library:'<rect x="3" y="4" width="7.5" height="16" rx="2"/><rect x="13.5" y="4" width="7.5" height="16" rx="2"/><path d="M6 8h1.5m9 0h1.5M6 16h1.5m9 0h1.5"/>',
 footprint:'<circle cx="6" cy="5" r="2"/><circle cx="18" cy="19" r="2"/><path d="M6 7v4h12v6M10 5h10M4 19h10"/>',
 profile:'<circle cx="12" cy="7.4" r="4"/><path d="M4 20C4 12.8 20 12.8 20 20Z"/>',
 add:'<path d="M12 5v14M5 12h14"/>'
}
function playlogIcon(name){return '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round">'+(playlogGlyphs[name]||'')+'</svg>'}
