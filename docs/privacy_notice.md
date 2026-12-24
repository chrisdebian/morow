# MOROW Privacy Notice

**Version:** 1.2 (draft — pre-launch)
**Last updated:** 2026-12-24
**Applies to:** MOROW Android app (beta and any future releases)

---

## Who we are

MOROW (Maintaining Our Rights of Way) is an open source project maintained by volunteers.
The data controller for the purposes of UK GDPR is the MOROW project lead.

**Contact:** [cjhandrew@gmail.com](mailto:cjhandrew@gmail.com)
or open an issue at [github.com/chrisdebian/morow](https://github.com/chrisdebian/morow/issues).

---

## What data we collect and why

We collect only what is necessary for the app to work. The table below lists every
category of personal data, together with the reason for collecting it and the lawful
basis under UK GDPR.

| Data | Why we collect it | Lawful basis |
|---|---|---|
| OSM username | To identify your account and associate walks with you | Consent |
| Location (GPS) during a walk | To record your route and match it to PRoW paths | Consent |
| Walk records (path, distance, duration, timestamp) | To calculate points and display your walk history | Consent |
| Activity type (walker, cyclist, horse rider, etc.) | To show you the correct eligible paths | Consent |
| Units preference (metric or imperial) | To display distances in your preferred unit | Consent |
| Consent record (timestamp, version) | To demonstrate that you gave informed consent | Legal obligation |

We do **not** collect your real name, email address, phone number, device identifier,
or any information beyond what is listed above.

We do **not** use advertising SDKs, analytics trackers, or crash-reporting services
that send your data to third parties.

---

## GPS traces and OpenStreetMap

A core feature of MOROW is uploading a GPS trace to OpenStreetMap after each walk.
This is the contribution that helps build the open map.

**Important:** once a trace is uploaded to OSM, it is governed by the
[OpenStreetMap Privacy Policy](https://wiki.osmfoundation.org/wiki/Privacy_Policy)
and the OpenStreetMap Contributor Terms — not by this notice.
Traces uploaded to OSM as **public** or **identifiable** are visible to other users.
You can choose to upload as **trackable** (no personal association) or **private**
(statistics only, no trace visible). MOROW will explain these options clearly before
each upload.

MOROW also asks OpenStreetMap for permission to read your GPS traces, including private ones.
It uses this only to look for a walk in your list of traces when an upload may have arrived
without OpenStreetMap's reply reaching the phone, so the same walk isn't uploaded twice.
The list isn't sent to MOROW's server.

---

## Checking for new versions

When the app starts, it makes one small request to `updates.2e0fru.uk`, a server run by
the developer, to find out where new versions are published. It sends nothing about you;
like any web server it sees your IP address, but it keeps no access log. The app then asks
that release host (currently GitHub) for the latest version. If a newer version exists, the
app shows a notice; tapping it opens the release page in your browser. Nothing is downloaded
or installed automatically.

---

## Who we share data with

| Recipient | Purpose | Location |
|---|---|---|
| Mythic Beasts Ltd (processor) | Cloud hosting for the MOROW backend database | UK |
| OpenStreetMap Foundation (separate controller) | GPS trace uploads via OSM Traces API | Worldwide (per OSM policy) |

No data is sold, rented, or shared with advertisers or data brokers.

Mythic Beasts Ltd processes data on our behalf as a UK-based hosting provider subject
to UK GDPR. Their standard terms of service cover data processing obligations in
accordance with Article 28 UK GDPR.

---

## How long we keep your data

| Data | Retention period |
|---|---|
| Walk records and points | Retained while your account is active |
| Consent record | Retained for 7 years after account closure (legal obligation) |
| All other data | Deleted within 30 days of a verified erasure request |

GPS traces you have uploaded to OSM are outside our control after upload.
Contact the OpenStreetMap Foundation directly to manage those.

---

## Your rights

Under UK GDPR you have the following rights. To exercise any of them,
contact us using the details at the top of this notice.

- **Right of access** — you can ask for a copy of all personal data we hold about you.
- **Right to erasure** ("right to be forgotten") — you can ask us to delete your account
  and all associated data. The app also provides an in-app account deletion option.
- **Right to rectification** — you can ask us to correct inaccurate data.
- **Right to portability** — you can export your walk history as GPX files at any time.
- **Right to object** — you can object to processing at any time, including by withdrawing
  consent. Withdrawing consent means you can no longer use the app, but it does not affect
  the lawfulness of processing before withdrawal.
- **Right to restrict processing** — in certain circumstances you can ask us to pause
  processing while a dispute is resolved.

We will respond to all requests within one calendar month.

---

## Children

MOROW is not directed at children under 13. We do not knowingly collect personal data
from anyone under 13. If you believe a child has provided us with personal data without
appropriate consent, please contact us and we will delete it promptly.

---

## Cookies and local storage

The MOROW app uses on-device storage only (Flutter shared preferences and a local SQLite
database) to store your preferences and cached walk data. We do not use browser cookies
or cross-site tracking.

---

## Changes to this notice

We will update this notice when our data practices change. The version number and
"last updated" date at the top will change with each revision. Significant changes
will be announced in the app and in the repository changelog.

---

## How to complain

If you are unhappy with how we handle your personal data, you have the right to lodge
a complaint with the UK Information Commissioner's Office (ICO):

**ICO** — [ico.org.uk](https://ico.org.uk) | helpline: 0303 123 1113

We would always prefer to resolve concerns directly first — please contact us before
escalating to the ICO.
