<p align="center">
  <img src="docs/images/fixmatch.png" width="100%" alt="FixMatch — Home repair booking">
</p>

<p align="center">
  <img alt="In development" src="https://img.shields.io/badge/In_development-1649A0?style=flat-square">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-065B9D?style=flat-square&amp;logo=flutter&amp;logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-006E90?style=flat-square&amp;logo=dart&amp;logoColor=white">
  <img alt="Supabase" src="https://img.shields.io/badge/Supabase-116450?style=flat-square&amp;logo=supabase&amp;logoColor=white">
  <img alt="Thai interface" src="https://img.shields.io/badge/Thai_UI-213754?style=flat-square">
</p>

**FixMatch** is a Thai-language mobile app for booking home repairs. Customers and technicians can discuss photos, agree on a quote and track the work in one booking. If the repair needs extra parts, the customer can review the added cost before approving it.

<!--
APP PREVIEW: Add the four PNGs to docs/images/ using the names below.
Remove this instruction and the surrounding comment markers to show the preview.
Use test accounts and hide real names, addresses, phone numbers and chat content.

## App preview

<p align="center">
  <img src="docs/images/customer-home.png" width="23%" alt="Customer home">
  <img src="docs/images/booking-details.png" width="23%" alt="Booking details">
  <img src="docs/images/chat.png" width="23%" alt="Booking chat">
  <img src="docs/images/my-jobs.png" width="23%" alt="Technician job dashboard">
</p>
-->

## From request to repair

```mermaid
flowchart TD
    A["Customer requests a repair"] --> B["Technician reviews the request"]
    B -->|Decline| C["Request declined"]
    B -->|Accept| D["Technician sends a quote"]
    D --> E["Customer confirms the price"]
    E --> F["Technician starts work"]
    F -->|No extra cost| G["Technician completes the repair"]
    F -->|Extra cost proposed| H{"Customer decision"}
    H -->|Approve| I["Continue with approved changes"]
    H -->|Decline| J["Keep original scope"]
    I --> G
    J --> G
    classDef main fill:#0B315B,stroke:#459EFF,color:#FFFFFF
    classDef decision fill:#063B49,stroke:#32D4E6,color:#FFFFFF
    class A,D,F,G main
    class E,H decision
```

## Inside FixMatch

- 📷 **Customer bookings** · Choose a time and address, attach up to five photos and retry failed uploads without booking twice.
- 🧰 **Technician dashboard** · Swipe between new requests, active jobs and completed work.
- 💬 **Booking chat** · Exchange photos and messages, check read receipts and open the phone dialer during eligible booking stages.
- 🧾 **Extra costs** · Technicians can withdraw a pending request. Customers can approve or decline it.

<h2 align="center">Built with</h2>

<p align="center">
  <img src="https://skillicons.dev/icons?i=flutter,dart,supabase,postgres&amp;theme=dark" alt="Flutter, Dart, Supabase and PostgreSQL">
  <br>
  <sub>Material 3 · Riverpod · go_router · Supabase Realtime · Private Storage</sub>
</p>

<details>
<summary><strong>Architecture &amp; source code</strong></summary>

```mermaid
flowchart TD
    A["Customer screens"] --> C["Riverpod providers"]
    B["Technician screens"] --> C
    C --> D["Feature repositories and services"]
    D --> E["PostgreSQL and RPCs"]
    D --> F["Supabase Realtime"]
    D --> G["Private Storage"]
    classDef app fill:#0B315B,stroke:#459EFF,color:#FFFFFF
    classDef data fill:#063B49,stroke:#32D4E6,color:#FFFFFF
    class A,B,C,D app
    class E,F,G data
```

Booking photos stay in private storage. The app requests temporary signed links when a user opens the booking details.

[App features](lib/features/) · [Backend](supabase/) · [Tests](test/) · [Project notes](docs/)

</details>

## Roadmap

- [x] Booking requests, photo uploads and job tracking
- [x] Real-time chat, quotes and additional cost approvals
- [ ] Customer ratings and reviews after completed repairs

---

<p align="center">
  <a href="#from-request-to-repair">Booking flow</a> ·
  <a href="#inside-fixmatch">Features</a> ·
  <a href="#roadmap">Roadmap</a>
  <br>
  <sub>Computer Engineering Capstone · Built by <a href="https://github.com/walidteh05"><strong>Walid</strong></a></sub>
</p>
