# MOROW Branding Guide

## Name

**MOROW** — always written in all capitals. Never "Morow", "morow", or any other variation.

## Tagline

> Know the way. Respect the way.

The full stop after each sentence is part of the tagline.

## App Icon

### Concept

A white upward-pointing waymarker arrow on a circular dark forest green background. Four coloured dots at cardinal positions represent the four PRoW designations recognised by MOROW:

| Position | Colour | PRoW type |
|---|---|---|
| Top | Yellow | Public footpath |
| Left | Blue | Bridleway |
| Right | Purple | Restricted byway |
| Bottom | Red | Byway open to all traffic |

The arrow references the real-world waymarker posts used on UK public rights of way. The four dots encode the MOROW data model directly into the icon, so the identity and the map legend are consistent from first glance.

### Files (1024 × 1024 px)

| File | Purpose |
|---|---|
| `morow_icon_primary_1024.png` | Store listing, general use |
| `morow_icon_marketing_1024.png` | Marketing use — includes wordmark and tagline |
| `morow_adaptive_foreground.png` | Android adaptive icon foreground (logo on transparent background) |
| `morow_adaptive_background.png` | Android adaptive icon background (cream/parchment) |

## Colour Palette

### Brand colours

| Name | Use |
|---|---|
| Dark forest green | Icon background, primary UI accent |
| Cream / parchment | Adaptive icon background, map background tones |

Exact hex values to be confirmed from the final brand palette file (`morow_brand_palette.png`) and recorded here before the first release.

### PRoW route colours

These colours follow the standard UK waymarker post convention used by Natural England and local highway authorities:

| Colour | PRoW designation | OSM tag |
|---|---|---|
| Yellow | Public footpath | `public_footpath` |
| Blue | Bridleway | `bridleway` |
| Purple | Restricted byway | `restricted_byway` |
| Red | Byway open to all traffic | `byway_open_to_all_traffic` |

These colours must be used consistently across the map layer, the icon, and all documentation. See `ARCHITECTURE.md § Map Colour Convention` for the definitive table.

## GitHub / Repository Banner

`morow_banner_github_1920x640.png` (1920 × 640 px) — UK countryside photograph with icon, MOROW wordmark, tagline, and PRoW colour legend. Used as the README hero image.

## Typography

TBD — to be settled with the final brand assets and recorded here.

## Rules

- Do not render the wordmark on the launcher icon. The graphic alone carries the identity at small sizes.
- Do not abbreviate the tagline or omit the full stops.
- Do not write MOROW in any case other than all-capitals.
- British English throughout all user-visible strings, documentation, and marketing copy.
