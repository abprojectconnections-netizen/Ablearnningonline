import 'status_pill.dart';

/// Course status from the API as the pill shown in every course list.
StatusPill courseStatusPill(String status) => switch (status) {
      'published' => const StatusPill(label: 'เผยแพร่แล้ว'),
      'pending_review' =>
        const StatusPill(label: 'รอตรวจ', variant: StatusPillVariant.warn),
      'rejected' =>
        const StatusPill(label: 'ไม่ผ่าน', variant: StatusPillVariant.error),
      'draft' =>
        const StatusPill(label: 'ฉบับร่าง', variant: StatusPillVariant.neutral),
      'archived' =>
        const StatusPill(label: 'เก็บถาวร', variant: StatusPillVariant.neutral),
      _ => StatusPill(label: status, variant: StatusPillVariant.neutral),
    };

/// Job posting status from the API.
StatusPill jobStatusPill(String status) => switch (status) {
      'open' => const StatusPill(label: 'เปิดรับสมัคร'),
      'closed' => const StatusPill(
          label: 'ปิดรับสมัคร', variant: StatusPillVariant.neutral),
      _ => StatusPill(label: status, variant: StatusPillVariant.neutral),
    };

/// Payment status from the API, for one-line summaries.
String paymentStatusLabel(String status) => switch (status) {
      'paid' || 'success' => 'ชำระแล้ว',
      'pending' => 'รอชำระ',
      'failed' => 'ไม่สำเร็จ',
      'cancelled' => 'ยกเลิก',
      'refunded' => 'คืนเงินแล้ว',
      _ => status,
    };
