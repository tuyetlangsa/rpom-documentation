# Pricing Runtime Full Cheatsheet Design

## Mục tiêu

Tạo một infographic duy nhất chứa đầy đủ nội dung giải thích thứ tự xử lý pricing và tính tiền trong backend RPOM. Infographic phải dùng được để tự học, tra cứu và phóng lớn khi trình chiếu; không được rút gọn thành bản slide tóm tắt.

## Đầu ra

- Một ảnh PNG dọc, chiều rộng khoảng 2400 px và chiều cao đủ để giữ chữ dễ đọc, dự kiến khoảng 8000 px.
- Một bản SVG editable có nội dung và bố cục tương đương PNG.
- Lưu trong `docs/diagrams/` bằng tên phân biệt với bản cheatsheet 16:9 hiện có.
- Giữ nguyên bản 16:9 hiện tại, không ghi đè.

## Cấu trúc nội dung

Infographic đọc từ trên xuống dưới và gồm đủ chín phần:

1. Bức tranh tổng thể: chuỗi từ cấu hình ERP đến Ticket.
2. Hệ thống bảng giá: PriceTable, PriceVariant, PriceEntry, điều kiện hiệu lực, specificity và công thức BasePrice/DisplayPrice.
3. Logic Get Menu: dữ liệu đầu vào, resolver, availability, area lock, set menu và điều kiện ẩn món.
4. Logic Add Cart: validation, resolve giá lại, set menu, merge rule, snapshot CartItem và CartRecompute.
5. Logic Send Order: validation, stock, kitchen routing, CartItem sang OrderItem, recompute và auto discount.
6. Logic Apply Discount: auto/manual, điều kiện ticket/item, fixed amount chuyển thành percent và manual override.
7. Logic Ticket Recompute: đọc OrderItem, re-evaluate policy, tính từng dòng, rebuild TicketItemSum, cộng Ticket header và RefundAmount.
8. Ma trận thao tác và service recompute được gọi.
9. Sáu nguyên tắc ghi nhớ về menu, snapshot giá, send order, discount và recompute.

## Bố cục và phong cách

- Nền sáng, chữ xanh navy, accent xanh dương và tím giống bản 16:9 đã duyệt.
- Mỗi phần là một card lớn có số thứ tự, tiêu đề, flow nhỏ và nội dung chi tiết.
- Công thức hiển thị trong khối monospace riêng để tránh nhầm thứ tự toán học.
- Dùng bảng ở các đoạn cần so sánh như specificity, auto/manual discount và recompute trigger.
- Các entity, service và field C# giữ nguyên tiếng Anh; phần giải thích dùng tiếng Việt có dấu.
- Không dùng nhân vật, ảnh trang trí, logo hoặc watermark.

## Yêu cầu độ chính xác

- Nội dung phải phản ánh source backend đã rà soát, không bổ sung hành vi chưa tồn tại.
- Không được bỏ các caveat quan trọng: backend resolve giá lại khi add cart; một item không có giá bị ẩn; UnitPrice là snapshot; SendOrder có thể recompute hai lần; TicketRecompute chỉ re-evaluate policy đang gắn và không đọc lại bảng giá.
- Toàn bộ chữ được render deterministically trong SVG để tránh lỗi chính tả của mô hình sinh ảnh.
- PNG phải được xuất từ SVG và kiểm tra kích thước, khả năng đọc, text overflow và sự hiện diện của đủ chín phần.

## Không thuộc phạm vi

- Không thay đổi source backend hoặc pricing behavior.
- Không thay đổi tài liệu pricing hiện có.
- Không thay thế bản cheatsheet 16:9 đã tạo.
- Không thêm ví dụ số tiền giả nếu chưa có trong nội dung đã duyệt.

## Tiêu chí hoàn thành

- PNG và SVG tồn tại trong `docs/diagrams/`.
- Có đủ chín phần và toàn bộ công thức của pricing line/header.
- Không có text overflow, lỗi dấu tiếng Việt hoặc thuật ngữ bị viết sai.
- Có thể đọc khi mở ảnh ở 100% trên màn hình và phóng to để tra cứu.
