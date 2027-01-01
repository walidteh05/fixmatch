# FixMatch · สถานะสำหรับเริ่ม session

แอปภาษาไทยสำหรับจองช่างซ่อมบ้าน โครงงานปริญญาตรี ใช้ Flutter/Dart, Riverpod, GoRouter และ Supabase
อ่าน [ภาพรวม](../README.md) และ [กฎที่เกี่ยวข้อง](BUSINESS_RULES.md) ก่อนเปลี่ยนพฤติกรรม

## จุดส่งต่องาน

**Phase 09.11 และ 09.11.1 ผ่าน Automated Tests และ Owner Emulator Verification แล้ว งานถัดไปคือ Phase 09.12 Final Regression Testing**
ฐานก่อนแก้ Phase 09.11 ตรวจ local วันที่ 2026-12-31 บน main ที่ 114e00b

| ระดับหลักฐาน | สิ่งที่ทราบ |
|---|---|
| Implemented | พบโค้ดและ test cases ด้านล่าง รวมถึงการรับ event ค่าใช้จ่ายในหน้ารายละเอียดทั้งสองฝั่ง |
| Previously verified · เจ้าของรายงาน | Flutter tests 400/400 PASS ที่ e0459de และ Additional Cost Backend เคย apply และตรวจผ่าน 20/20 |
| Automated · Phase 09.11 | working tree บนฐาน 114e00b ผ่าน flutter analyze, targeted 69/69 และ flutter test 403/403 |
| Phase 09.11.1 · 2027-01-01 | หน้าช่างปิดปุ่มเสร็จสิ้นงานเมื่อมี pending และตรวจซ้ำก่อนส่ง แต่ยังเริ่มงานได้ ผ่าน flutter analyze, targeted 72/72 และ flutter test 406/406 ผ่าน Owner Emulator Verification แล้ว |
| Owner Emulator Verification | 2027-01-01 ผ่านการตรวจ Customer และ Technician, Pending, Reject, Withdraw, Approve, Realtime, In Progress, Completion Guard, Completed, Cancelled และ Historical Booking ตามผลที่เจ้าของรายงาน |
| Requires verification | ยังไม่ได้ตรวจสอบสถานะ Remote RPC และ RLS ซ้ำโดยตรง |
| Planned | Phase 09.12 Final Regression Testing ยังไม่เริ่ม |

## สิ่งที่มีในโค้ด

อ้าง path จาก root ของ repository ชุดทดสอบเป็นหลักฐานว่ามีกรณีทดสอบเท่านั้น

| ส่วนงาน | จุดเริ่มอ่าน |
|---|---|
| สร้าง booking แนบรูปและติดตามงาน | `lib/features/customer/booking/data/customer_booking_repository.dart`, `test/customer_booking_image_repository_test.dart` |
| ช่างจัดการงานและสถานะ | `lib/features/technician/data/technician_job_repository.dart`, `test/technician_job_detail_screen_test.dart` |
| Chat รูปภาพและโทรหาคู่จอง | `test/chat_room_screen_test.dart`, `test/chat_image_repository_test.dart`, `test/booking_phone_button_test.dart` |
| Quotation และเสนอ ตอบกลับ ถอนค่าใช้จ่ายเพิ่ม | `lib/features/quotation/data/`, `test/booking_quotation_data_layer_test.dart`, `test/booking_additional_cost_ui_test.dart` |
| Phase 09.10 Additional Cost Realtime Synchronization | `lib/features/chat/data/chat_realtime_service.dart`, `test/chat_realtime_booking_status_test.dart`, `test/customer_booking_history_screen_test.dart` |

## Roadmap

### Phase 09.11 · Agreed Service Cost Summary UI (Completed)

Customer และ Technician Booking Details ใช้ BookingServiceCostCard ร่วมกันทั้งสองฝั่งแล้ว
การ์ดแสดง totalAgreedAmount จาก backend เมื่อยอดสอดคล้องกับใบ accepted และ approvedAdditionalAmount
เรียงรายการ approved ตาม sequenceNumber ถ้ารายละเอียดไม่ครบใช้ยอดเพิ่มรวมที่ตรวจได้แทน ดูไฟล์ต่อไปนี้

- `lib/features/customer/booking_history/presentation/screens/customer_booking_detail_screen.dart`
- `lib/features/technician/presentation/screens/technician_job_detail_screen.dart`
- `lib/features/quotation/presentation/booking_service_cost_card.dart`
- `lib/features/quotation/domain/booking_additional_cost.dart`
- `test/booking_service_cost_card_test.dart`

แสดงราคาเดิมจาก accepted quotation, ค่าเพิ่ม approved และยอดตกลงที่ถูกต้อง
แสดง pending แยกต่างหาก ตัด pending, rejected และ cancelled ออกจากยอด
ใช้ข้อมูลเดิม รักษา Realtime ห้ามเพิ่ม database query หรือแก้ SQL/Backend
ไม่ทำ payment, VAT หรือ earnings

**Historical fixture** #5954EE91 ราคาเดิม 200 + approved 300 + 200 = **700 THB**
ใช้เป็นตัวอย่างคาดหวังเท่านั้น ข้อมูล remote อาจเปลี่ยนไปแล้ว

### Phase 09.12 · Final Regression Testing (ถัดไป)

ตรวจ automated regression และ security แยกจาก emulator สองบทบาท
บน emulator ตรวจยอดทั้งสองจอหลังเสนอ อนุมัติ ปฏิเสธ ถอน และ reconnect รวมถึงการปิดงานเมื่อมี pending
บันทึก commit และผลจริงแยกตามวิธีตรวจ

### Phase 10 · ยังไม่ตัดสินใจ

ต้องหารือเจ้าของก่อน รายการ reviews ใน README ยังไม่ได้กำหนดเป็น Phase 10

## ประเด็นค้าง

- พบ SQL untracked เดิม 20 ไฟล์ใน `supabase/drafts/` ครอบคลุม chat, phone, booking broadcast, quotation และ additional cost กลุ่มละ dry run, migration, rollback และ verification เก็บไว้ตามเดิม สถานะ Git ไม่บอกว่า remote ใช้ฉบับใด
- [Booking runtime plan](booking_runtime_validation_plan.md) มีกรณีช่างรับแล้วเป็น accepted โดยตรง ต้องเทียบกับ flow quotation ก่อนใช้เป็นเกณฑ์ ดู BUSINESS_RULES.md
- ไม่มีใบ accepted ที่ถูกต้องให้ซ่อนการ์ด ถ้า summary ไม่ครบหรือยอดขัดกัน แสดงเฉพาะค่าบริการหลักโดยไม่เดายอดรวม
- งานเฉพาะด้านดู [Address concurrency](customer_address_concurrency_test_plan.md) และ [Admin owner runbook](admin_foundation_owner_runbook.md)
