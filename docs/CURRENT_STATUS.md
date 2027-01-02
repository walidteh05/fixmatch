# FixMatch · สถานะสำหรับเริ่ม session

แอปภาษาไทยสำหรับจองช่างซ่อมบ้าน โครงงานปริญญาตรี ใช้ Flutter/Dart, Riverpod, GoRouter และ Supabase
อ่าน [ภาพรวม](../README.md) และ [กฎที่เกี่ยวข้อง](BUSINESS_RULES.md) ก่อนเปลี่ยนพฤติกรรม

## จุดส่งต่องาน

**Phase 10.7 · Technician Received Reviews** พัฒนาบน main ฐาน `4f3d62d` หลังเจ้าของ push Phase 10.6 (439/439) รอตรวจบน emulator และทดสอบสิทธิ์จริง
ผล local ผ่าน flutter analyze, targeted 80/80 และ flutter test 445/445 ใช้ข้อมูลจำลอง ไม่ได้เชื่อม Supabase จริง

| ระดับหลักฐาน | สิ่งที่ทราบ |
|---|---|
| Implemented | พบโค้ดและ test cases ด้านล่าง รวมถึงการรับ event ค่าใช้จ่ายในหน้ารายละเอียดทั้งสองฝั่ง |
| Previously verified · เจ้าของรายงาน | Flutter tests 400/400 PASS ที่ e0459de และ Additional Cost Backend เคย apply และตรวจผ่าน 20/20 |
| Automated · Phase 09.11 | working tree บนฐาน 114e00b ผ่าน flutter analyze, targeted 69/69 และ flutter test 403/403 |
| Phase 09.11.1 · 2027-01-01 | หน้าช่างปิดปุ่มเสร็จสิ้นงานเมื่อมี pending และตรวจซ้ำก่อนส่ง แต่ยังเริ่มงานได้ ผ่าน flutter analyze, targeted 72/72 และ flutter test 406/406 ผ่าน Owner Emulator Verification แล้ว |
| Owner Emulator Verification | 2027-01-01 ผ่านการตรวจ Customer และ Technician, Pending, Reject, Withdraw, Approve, Realtime, In Progress, Completion Guard, Completed, Cancelled และ Historical Booking ตามผลที่เจ้าของรายงาน |
| Requires verification | ยังไม่ได้ทดสอบสิทธิ์ Review RPC, RLS และ Storage ด้วยบัญชีต่างบทบาท |
| Phase 09.12.1 | Automated regression เสร็จแล้ว ผลรอบก่อน 409/409 PASS ไม่ได้รันซ้ำในรอบ preflight |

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

### Phase 09.12 · Final Regression Testing

Phase 09.12.1 เสร็จเฉพาะ automated regression เจ้าของเลื่อน manual end-to-end จนพัฒนาระบบรีวิวแล้ว
บน emulator ตรวจยอดทั้งสองจอหลังเสนอ อนุมัติ ปฏิเสธ ถอน และ reconnect รวมถึงการปิดงานเมื่อมี pending
บันทึก commit และผลจริงแยกตามวิธีตรวจ

### Phase 10 · Review & Rating with Photos

- Phase 10.4 ใช้ `AppRoute.customerServiceReview` ที่ `/customer/bookings/:bookingId/review` ดู `lib/features/reviews/presentation/customer_review_screen.dart` และ `test/customer_review_screen_test.dart` ส่วน `/customer/booking/review` ยังเป็นหน้าตรวจสอบก่อนจอง
- Phase 10.4 ผ่าน flutter test 429/429 เจ้าของยืนยันบน emulator ว่าเผยแพร่รีวิวงาน #5954EE91 ได้ 4 ดาว 3 รูป และพบสถานะ published พร้อม metadata uploaded 3/3 ใน Supabase
- ตรวจกล้องและคลังภาพ การซูม signed URL หมดอายุ การกลับเข้า Draft หลังเน็ตหลุดหรือปิดแอป การลบและส่งซ้ำ รวมถึงการย้อนกลับเมื่อเปิดลิงก์ตรง ข้อมูลในเครื่องก่อนส่งไม่ได้บันทึกอัตโนมัติ
- Phase 10.5 หน้ารายละเอียดลูกค้าที่เปิดอยู่แสดงคำเชิญครั้งเดียวเมื่อสถานะเปลี่ยนจาก in_progress เป็น completed และโหลดสำเร็จว่าไม่มีรีวิว เลือกดาวส่งต่อให้ฟอร์มหรือเลือกไว้ทีหลังได้ งานเก่าเปิดเองจากรายละเอียดเพื่อเขียน เขียนต่อ หรือดูรีวิวแบบอ่านอย่างเดียว
- ประวัติใช้ปุ่ม “รายละเอียดและรีวิว” สำหรับงานเสร็จ เพราะผลประวัติไม่มีสถานะรีวิว จึงไม่เรียกข้อมูลรีวิวเพิ่มรายแถว
- ค้างตรวจ Phase 10.5 บนสองเครื่อง ให้ช่างปิดงานขณะลูกค้าเปิดรายละเอียด ตรวจคำเชิญอัตโนมัติ เลือกไว้ทีหลังแล้วกลับมารีวิว และ reconnect โดยไม่แสดงคำเชิญซ้ำ
- Phase 10.6 หน้า Home และ Explore ใช้ `get_customer_approved_technicians_v3` รวมคะแนนและจำนวนในรายการเดิม หน้าช่างใช้ `get_technician_reviews` หน้าแรกสำหรับคะแนนและรีวิว เรียงใหม่ก่อน ครั้งละ 5 รายการ โหลดเพิ่มด้วยปุ่ม เมื่อเผยแพร่สำเร็จให้โหลดรายการช่างและรีวิวใหม่ผ่าน Riverpod
- Phase 10.7 ช่างที่อนุมัติแล้วเปิด “รีวิวที่ได้รับ” จากคะแนนหน้าแรกหรือเมนูโปรไฟล์ เส้นทาง `/technician/reviews` ใช้ ID บัญชีปัจจุบัน หน้าแรกใช้ข้อมูลหน้าเดียวกับรายการรีวิว โหลดครั้งละ 5 รายการ ดึงลงเพื่อเริ่มใหม่ได้ ใช้การ์ดและแกลเลอรีเดิมของ Phase 10.6
- รายละเอียดงานช่างเรียก `get_booking_review` เฉพาะงาน completed และแสดงเฉพาะข้อมูล published สำหรับผู้ชม หากไม่มีรีวิวหรือโหลดไม่ได้ยังดูรายละเอียดงานได้
- รอตรวจ Phase 10.7 ด้วยบัญชี Rafs บน emulator เทียบรีวิว 4 ดาว 3 รูปกับงานที่เสร็จ ตรวจการเปิดจากทั้งสองทาง การโหลดเพิ่มเมื่อมีเกิน 5 รีวิว การดึงรีเฟรชหลังลูกค้าเผยแพร่ การหมดอายุของลิงก์รูป การสลับบัญชี และสิทธิ์ของบัญชีถูกระงับ ตรวจแท็บและตำแหน่งเลื่อน My Jobs หลังย้อนกลับ
- รอตรวจ Rafs บน emulator เทียบงาน #5954EE91 ที่เจ้าของยืนยัน ตรวจคะแนนรวมกับรีวิวที่ยังเข้าเกณฑ์ ชื่อปิดบัง รูป 3 รูป การซูมและลองใหม่เมื่อ signed URL หมดอายุ รวมถึงการจองเมื่อโหลดรีวิวไม่ได้ เจ้าของเลื่อนการออกแบบ UI/UX ใหม่ทั้งแอปจนฟีเจอร์หลักเสร็จ

- Phase 10.1 ตรวจ source และ SQL ในเครื่องเสร็จแล้ว
- Phase 10.3 ดู `lib/features/reviews/` และ `test/review_data_layer_test.dart` ใช้ RPC รีวิว 5 ตัวและ Storage แยกจาก Marketplace ที่ยังใช้ v2 ผล local ผ่าน flutter analyze, targeted 10/10 และ flutter test 419/419 ใช้ข้อมูลจำลองสำหรับรีวิว
- ก่อนจองรูป ใช้ ReviewPhoto.prepare แปลงภาพนิ่งเป็น PNG จากพิกเซล ด้านยาวไม่เกิน 2048 px ตรวจขนาดก่อนและหลังแปลง เรียก slot จากไฟล์ที่แปลงแล้ว ทดสอบ EXIF/GPS และการหมุนภาพจากกล้องจริงเพิ่มเติม โหลด draft ล่าสุดเมื่อ retry และอย่าตีความผล null ว่ามีสิทธิ์เขียน
- Phase 10.2.1 ผล [preflight](../supabase/drafts/phase_10_2_1_review_preflight.sql) ก่อนติดตั้งพบ marketplace v2 และคู่จองที่ ID อาจเป็น null ขณะนั้นยังไม่มีระบบรีวิว
- Phase 10.2.2 เจ้าของยืนยันการสร้าง private bucket `review-images` และผล [dry run ฉบับแก้ไข](../supabase/drafts/phase_10_2_2_review_dry_run.sql) บน Supabase 26 PASS, 12 REVIEW ตรวจครบแล้ว, 0 FAIL
- เจ้าของรัน [migration](../supabase/drafts/phase_10_2_2_review_migration.sql) สำเร็จและรายงานผล [structural verification](../supabase/drafts/phase_10_2_2_review_verification.sql) 13/13 PASS ห้ามรัน migration ซ้ำ สถานะใน migration history ยังไม่ยืนยัน
- Phase 10.2.3 รอทดสอบเจ้าของงาน ลูกค้าคนอื่น ช่าง และ anon รวมถึง signed URL, retry, การลบพร้อมเผยแพร่ และผล marketplace v2/v3 ดู [กฎรีวิว](BUSINESS_RULES.md) ส่วน [rollback](../supabase/drafts/phase_10_2_2_review_rollback.sql) ใช้เฉพาะระบบที่ยังไม่มีข้อมูลและคง bucket เดิมไว้
- เจ้าของเลือกแบบ B ให้ backend ปิดบังชื่อผู้รีวิวก่อนส่ง เช่น `waris05` → `wa***` ใช้ “ลูกค้า FixMatch” เมื่อชื่อสั้นเกินไปหรือไม่มีชื่อ และใช้ avatar กลาง ห้ามส่งชื่อเต็ม UUID ลูกค้า เบอร์โทร ที่อยู่หรือรายละเอียดการจองให้ผู้ชม

## ประเด็นค้าง

- ใน `supabase/drafts/` ยังมี SQL เดิม untracked 20 ไฟล์ ส่วนชุด Review 5 ไฟล์อยู่ใน Git แล้ว
- [Booking runtime plan](booking_runtime_validation_plan.md) มีกรณีช่างรับแล้วเป็น accepted โดยตรง ต้องเทียบกับ flow quotation ก่อนใช้เป็นเกณฑ์ ดู BUSINESS_RULES.md
- ไม่มีใบ accepted ที่ถูกต้องให้ซ่อนการ์ด ถ้า summary ไม่ครบหรือยอดขัดกัน แสดงเฉพาะค่าบริการหลักโดยไม่เดายอดรวม
- งานเฉพาะด้านดู [Address concurrency](customer_address_concurrency_test_plan.md) และ [Admin owner runbook](admin_foundation_owner_runbook.md)
