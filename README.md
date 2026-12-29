<p align="center">
  <img src="docs/images/fixmatch.png" width="100%" alt="FixMatch — Home repair booking">
</p>

<p align="center">
  <img alt="In development" src="https://img.shields.io/badge/IN_DEVELOPMENT-1559BD?style=flat-square">
  <img alt="Computer Engineering capstone" src="https://img.shields.io/badge/COMPUTER_ENGINEERING-CAPSTONE-097F96?style=flat-square&amp;labelColor=172B48">
  <img alt="Thai UI" src="https://img.shields.io/badge/THAI_UI-243D60?style=flat-square">
</p>

**FixMatch** helps customers and technicians agree on a repair before work begins. Each booking keeps the problem photos, appointment, conversation and quote together.

## How a repair works

| Stage | Customer | Technician |
| :--- | :--- | :--- |
| **01 ·  Request** | Describe the issue, attach up to five photos and choose a time and address. | Review the request and ask questions in chat. |
| **02 ·  Quote** | Review the proposed price and confirm the appointment. | Accept the request and send a quote. |
| **03 ·  Repair** | Review any extra costs and approve or decline them. | Start the job and request approval if the scope changes. |
| **04 ·  Finish** | Find the completed booking in the booking history. | Mark the repair complete and view it in past jobs. |

## Inside the app

- **Live chat** · Exchange messages and photos, see read receipts and open images full screen.
- **Private photos** · Booking photos use temporary signed links. Failed uploads can be retried without creating another booking.
- **Job tracking** · Technicians can swipe between new requests, active jobs and job history.

## Built with

| Layer | Technology |
| :--- | :--- |
| Mobile app | Flutter · Dart · Material 3 |
| State & navigation | Riverpod · go_router |
| Data & services | Supabase · PostgreSQL · Realtime · Storage |

<details>
<summary><strong>Explore the code</strong></summary>

- [Application features](lib/features/) — customer and technician screens, chat and quotes
- [Supabase](supabase/) — database and backend changes
- [Tests](test/) — widget tests and booking scenarios
- [Project notes](docs/) — development documentation

</details>

**Planned** · Customer ratings and reviews after a completed repair.

---

<p align="center">Built by <a href="https://github.com/walidteh05"><strong>Walid</strong></a> · Computer Engineering Capstone</p>
