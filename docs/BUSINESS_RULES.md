# FixMatch · กฎการทำงาน

## ขอบเขตหลักฐาน

หลักฐานจาก Dart, test cases และ SQL ในเครื่อง แยกผล deployment ที่เจ้าของยืนยันไว้ในหัวข้อรีวิว
เงื่อนไข RPC ด้านล่างอ้างถึง **สัญญาใน local drafts** ซึ่งเป็นไฟล์ untracked ณ วันที่ตรวจ
ปุ่มใน UI ไม่ยืนยัน authorization และไฟล์ SQL ไม่ยืนยัน deployment หรือ RLS บน remote
ทุก path เริ่มจาก root ของ repository

## Booking lifecycle และผู้มีสิทธิ์

Customer คือเจ้าของ booking และ Technician คือช่างที่ระบุใน booking นั้น
ตรวจ identity และ role ทั้งคู่ตาม RPC ที่เกี่ยวข้อง ช่างในตารางต้อง approved เว้นแต่ระบุไว้
แยกสถานะ booking ออกจากสถานะ quotation และ additional cost เสมอ

| Booking เดิม | การกระทำ | ผู้ทำ | Booking ใหม่ | เงื่อนไข |
|---|---|---|---|---|
| pending | รับคำขอเพื่อเสนอราคา | Technician | awaiting_quote | ไม่ส่ง reason code |
| awaiting_quote | ส่งราคา | Technician | quote_sent | สร้าง quotation สถานะ sent |
| quote_sent | request_revision | Customer | awaiting_quote | ใบล่าสุด sent เปลี่ยนเป็น revision_requested |
| quote_sent | accept | Customer | accepted | ใบล่าสุด sent เปลี่ยนเป็น accepted |
| pending, awaiting_quote, quote_sent | ปฏิเสธงาน | Technician | rejected | ต้องมีเหตุผลช่าง |
| pending, awaiting_quote, quote_sent, accepted | ยกเลิก | Customer | cancelled | ต้องมีเหตุผลลูกค้า ยกเลิกไม่ได้เมื่อเริ่มงานแล้ว |
| accepted | เริ่มงาน | Technician | in_progress | suspended ก็ได้ ไม่ส่ง reason code |
| in_progress | ปิดงาน | Technician | completed | suspended ก็ได้ ไม่ส่ง reason code ต้องไม่มีค่าเพิ่ม pending |

- เหตุผลช่างใช้ unavailable, not_qualified, outside_service_area หรือ other ลูกค้าใช้ customer_request หรือ other
- เมื่อ rejected หรือ cancelled จาก quote_sent ต้องยกเลิกใบ sent หนึ่งใบพอดี ถ้ายกเลิก booking ให้เปลี่ยนค่าเพิ่ม pending เป็น cancelled ด้วยเหตุผล booking_cancelled
- completed, cancelled และ rejected อยู่ในประวัติ ไม่มี transition ออกตาม flow นี้
- เทียบ CustomerBookingStatus และ canCustomerCancel ใน `lib/features/customer/booking_history/domain/customer_booking_history_models.dart` กับ TechnicianJobStatus ใน `lib/features/technician/domain/technician_job.dart`
- อ้าง transition_booking ใน `supabase/drafts/phase_09_3_1_additional_cost_migration.sql` ยกเว้นการส่งและตอบราคาซึ่งใช้ RPC ด้านล่าง

## Quotation และการแก้ราคา

- send_booking_quotation รับคำอธิบายหลัง trim 1–1,000 ตัวอักษร และจำนวนเต็ม 1–999,999 บาท เก็บประวัติโดยเพิ่ม revision_number จากค่าสูงสุดทีละหนึ่ง เริ่มที่ 1
- respond_booking_quotation ให้ลูกค้าตอบใบล่าสุดเมื่อช่าง approved การขอแก้ราคาเปิดให้ช่างส่ง revision ใหม่ การยอมรับเป็นจุดที่ตกลงราคาเดิม
- ดู `supabase/drafts/phase_07_3_2_quotation_migration.sql`, `lib/features/quotation/data/booking_quotation_repository.dart` และ `test/booking_quotation_data_layer_test.dart`

## Additional cost และยอดตกลงที่มีอยู่

ทำรายการใหม่ได้ใน accepted หรือ in_progress โดยไม่เปลี่ยนสถานะ booking
draft ตรวจคู่จองและปฏิเสธเมื่อ pii_redacted_at มีค่า

| RPC | สิทธิ์และผล |
|---|---|
| send_booking_additional_cost | ช่าง approved มีใบ accepted และห้องสนทนา เสนอจำนวนเต็มอย่างน้อย 1 บาท คำอธิบายหลัง trim 1–1,000 ตัวอักษร มี pending ได้ครั้งละหนึ่งรายการต่อ booking |
| respond_booking_additional_cost | ลูกค้าตอบ pending ด้วย approve → approved หรือ reject → rejected เฉพาะ approve ต้องตรวจว่าช่างยัง approved และยอดก่อน/หลังยังตรง |
| withdraw_booking_additional_cost | ช่าง approved หรือ suspended ถอน pending → cancelled ด้วยเหตุผล technician_withdrawn |

**ยอดตกลง = ราคาใบ accepted + ผลรวม amount เฉพาะ approved** เพดาน 999,999 บาทรวมข้อเสนอใหม่
pending ยังไม่รวมในยอด ส่วน rejected และ cancelled ไม่นับ ห้ามรวม total_after ของแต่ละรายการซ้ำ
pending ขวางการปิดงาน แต่ไม่มีเงื่อนไขนี้ตอนเริ่มงานใน draft

- get_booking_details ใน draft 09.3.1 ข้างต้นส่งข้อมูลสรุปให้ BookingAdditionalCostSummary ซึ่งรองรับฟิลด์ที่เป็น null
- canOfferBookingAdditionalCost ตรวจ canSend, สถานะงาน, originalAmount, approvedAdditionalAmount, totalAgreedAmount ที่สอดคล้องกัน ยอดต่ำกว่าเพดาน และไม่มี pending
- ดู `lib/features/quotation/domain/booking_additional_cost.dart`, `lib/features/quotation/data/booking_additional_cost_repository.dart`, `lib/features/quotation/application/booking_additional_cost_providers.dart` และ `test/booking_additional_cost_data_layer_test.dart`
- canDisplayBookingServiceCost ใน `lib/features/quotation/presentation/booking_service_cost_card.dart` รองรับ accepted, in_progress, completed และ cancelled เมื่อมีใบ accepted ที่ ID, revision, ราคาและคำอธิบายถูกต้อง การแสดงใบเดิมไม่ได้แปลว่าเรียกเก็บเงินแล้ว

## Chat, โทรศัพท์ และรูปภาพ

| ช่องทาง | เงื่อนไขที่พบ |
|---|---|
| อ่าน Chat | private.chat_booking_access ให้ลูกค้าและช่าง approved ที่เป็นคู่จองอ่านได้ทั้ง 8 สถานะ รวมงานสิ้นสุดแล้ว ช่าง suspended อ่านได้เฉพาะ accepted และ in_progress |
| ส่ง Chat | ลูกค้าและช่าง approved ส่งได้ใน pending, awaiting_quote, quote_sent, accepted, in_progress ช่าง suspended ส่งไม่ได้ ข้อความ text หลัง trim ยาว 1–2,000 ตัวอักษร รูปใช้ message_type image และ body เป็น null |
| โทร | get_booking_counterpart_phone ให้คู่จองขอเบอร์อีกฝ่ายเมื่อช่าง approved และ booking เป็น awaiting_quote, quote_sent, accepted หรือ in_progress เท่านั้น |
| รูป booking | ฝั่งแอปรับสูงสุด 5 รูป ใช้ private storage และ signed links ชั่วคราวสำหรับดูรูป |
| รูป Chat และ booking | repository ตรวจชนิดจาก bytes รองรับ JPEG, PNG, WebP ขนาดไม่เกิน 5 MiB ต่อไฟล์ ไม่รับไฟล์ว่าง |

Chat และโทรถูกปิดเมื่อ pii_redacted_at มีค่า ตรวจเงื่อนไขจาก
`supabase/drafts/phase_06_3_7_chat_migration.sql` และ `supabase/drafts/phase_06_6_3_phone_migration.sql`
ร่วมกับ `lib/features/chat/domain/chat_models.dart`, `lib/features/phone/data/booking_counterpart_phone_repository.dart`,
`lib/features/customer/booking/data/customer_booking_image_repository.dart` และ `lib/features/chat/data/chat_image_repository.dart`

## Realtime ที่มีอยู่

- broadcast_booking_cost_changed ใน draft 09.3.1 ส่ง private event booking_cost_changed เมื่อเพิ่มรายการหรือเปลี่ยนสถานะ
- `lib/features/chat/data/chat_realtime_service.dart` แปลง event เป็น ChatRealtimeOperation.costChanged แยกจาก statusChanged
- หน้ารายละเอียดทั้งสองใน [CURRENT_STATUS](CURRENT_STATUS.md) กรอง booking ที่เกี่ยวข้องและเรียก _refreshBookingCostData เมื่อรับการเปลี่ยนแปลงหรือเชื่อมต่อสำเร็จ ฝั่งลูกค้า invalidate ทั้ง detail และ history ของผู้ใช้ที่ล็อกอิน ใช้ข้อมูลที่โหลดใหม่เป็นแหล่งยอดเงิน
- ดู `test/chat_realtime_booking_status_test.dart`, `test/chat_room_screen_test.dart`, `test/chat_inbox_screen_test.dart` และ `test/technician_job_detail_screen_test.dart`

## Phase 09.11 · ข้อกำหนดที่วางแผนไว้

ยังไม่ได้ทำ UI สรุปยอดครบทั้งสองบทบาท ให้ใช้ BookingServiceCostCard เดิมแสดงราคาเดิม รายการ approved และยอดตกลง แยก pending ออกจากยอด
ใช้ summary และ Realtime เดิม ห้ามเพิ่ม query หรือแก้ Backend/SQL ไม่รวม payment, VAT หรือ earnings

## Phase 10 · รีวิวและคะแนนหลังจบงาน

เจ้าของยืนยันว่าติดตั้ง [Review SQL](../supabase/drafts/phase_10_2_2_review_migration.sql) บน Supabase และผ่านการตรวจโครงสร้าง 13/13 แล้ว กฎต่อไปนี้อ้างอิง SQL ยังไม่ได้ทดสอบสิทธิ์จริง และยังไม่มี Flutter Data Layer หรือ UI รีวิว

### สิทธิ์และข้อมูล

- เฉพาะลูกค้าที่ล็อกอินและเป็นเจ้าของ booking สถานะ `completed` เขียนรีวิวได้ทันทีหรือภายหลัง รวมงานเก่าที่ไม่มีใบเสนอราคา ไม่เปลี่ยนสถานะงาน
- `private.review_eligible` และ `private.review_lock` ตรวจคู่จองทั้งสองคน ต้องมี ID ต่างกัน บทบาทตรง ช่าง `approved` และ `pii_redacted_at` เป็น null หากช่างถูกระงับหรือคู่จองขาดคุณสมบัติ รีวิวจะไม่ปรากฏและไม่ถูกนับ
- `booking_reviews.booking_id` เป็น UNIQUE รวมถึงฉบับร่าง ให้คะแนนจำนวนเต็ม 1–5 ดาว ความคิดเห็นไม่บังคับ ตัดช่องว่างหัวท้ายแล้วไม่เกิน 1,000 ตัวอักษร ข้อความว่างเก็บเป็น null
- แนบได้ 0–5 รูป ลำดับ 1–5 ไม่ซ้ำ ไฟล์ละ 1 ไบต์ถึง 5 MiB เฉพาะ JPEG, PNG, WebP ใน private bucket `review-images` แยกจากรูปงานและแชต

### Draft และการเผยแพร่

1. `prepare_booking_review` รับรายการรูปทั้งหมดและจอง path ให้แต่ละรูป ครั้งแรกใช้ revision ว่าง เมื่อแก้ไขใช้ `revision` ล่าสุด ส่งข้อมูลเดิมซ้ำได้โดยไม่สร้างรีวิวซ้ำ อัปโหลดเฉพาะรูปที่ขาด ห้ามเขียนทับ
2. เจ้าของ Draft เรียก `remove_booking_review_image` ด้วย booking ID, revision และ path จริง ถ้าไม่มีไฟล์จะคืนช่องทันที ถ้ามีไฟล์จะเข้าสู่ `removing` ให้ลบผ่าน Storage API แล้วเรียก RPC ซ้ำด้วย revision ใหม่เพื่อยืนยันว่าไฟล์หายแล้ว ระหว่างนี้แก้รายการหรือเผยแพร่ไม่ได้
3. เมื่อขาดการเชื่อมต่อ โหลด `get_booking_review` ใหม่ ตรวจ path เดิมและ `stored` ก่อนทำต่อ ถ้ายังอยู่ใน `removing` ให้ลบเฉพาะไฟล์ที่ยังอยู่แล้วจบขั้นตอนผ่าน RPC หากเปลี่ยนรูปให้จอง path ใหม่แม้ขนาดและชนิดเท่าเดิม
4. `publish_booking_review` ตรวจสิทธิ์และ revision ซ้ำ ตรวจไฟล์ทุก path ขนาดและ MIME ใน metadata ก่อนเปลี่ยนเป็น `published` พร้อมกัน ส่งซ้ำด้วย revision เดิมได้หลังผลตอบกลับสูญหาย ผู้ใช้ทั่วไปแก้ไขหรือลบรีวิวและรูปหลังเผยแพร่ไม่ได้

### ผู้ชมและคะแนน

- `get_booking_review` ให้เจ้าของดู Draft และรีวิวที่เผยแพร่แล้ว ช่างคู่จองเห็นเฉพาะที่เผยแพร่แล้ว ส่วน `get_technician_reviews` ให้ลูกค้าที่ล็อกอินและช่างเจ้าของโปรไฟล์ดูรีวิวที่เผยแพร่ เรียงใหม่ก่อน แบ่งหน้าได้
- Option B ให้ backend แสดงสองอักขระแรกแล้วเติม `***` เช่น `Rafs` → `Ra***` ถ้าชื่อหลังตัดช่องว่างสั้นกว่า 3 อักขระหรือไม่มีชื่อ ใช้ “ลูกค้า FixMatch” ใช้ avatar กลาง ไม่ส่งชื่อเต็ม UUID ลูกค้า booking ID ที่อยู่ เบอร์โทรหรือราคาในข้อมูลรีวิวสำหรับผู้ชม
- `get_technician_reviews` และ `get_customer_approved_technicians_v3` นับเฉพาะรีวิว published ที่ยังมีสิทธิ์แสดง หนึ่งรีวิวนับครั้งเดียวไม่ขึ้นกับจำนวนรูป ปัดค่าเฉลี่ยหนึ่งตำแหน่ง ไม่มีรีวิวให้คืน `average_rating = null` และ `review_count = 0` โดยคง v2 เดิม
- การตรวจ metadata ไม่ยืนยันเนื้อหารูป ต้องระวังข้อมูลส่วนตัวในข้อความและภาพ และจัดการ EXIF/GPS ก่อนอัปโหลด

## ต้องตรวจสอบเพิ่มเติม

- `supabase/migrations/20261208120000_booking_technician_status_authorization.sql` และ [แผน runtime เดิม](booking_runtime_validation_plan.md) มีเส้นทางช่างรับเป็น accepted โดยตรง ต่างจาก flow quotation ข้างต้น ต้องตรวจเวอร์ชัน RPC จริงก่อนใช้เกณฑ์เก่า
- สิทธิ์ remote, RLS, Storage policies และการส่ง event ข้ามอุปกรณ์ยังไม่ได้ตรวจในรอบนี้ รวมถึงพฤติกรรม UI เมื่อ booking เก่าขาด summary อย่าแทนข้อมูลที่หายด้วยยอดศูนย์โดยไม่มีหลักฐาน
