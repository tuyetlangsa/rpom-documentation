'use strict';

const fs = require('fs');
const path = require('path');
const sharp = require(path.resolve(__dirname, '../../NextERP/node_modules/sharp'));

const WIDTH = 2400;
const PAGE_PADDING = 96;
const CONTENT_WIDTH = WIDTH - PAGE_PADDING * 2;
const SECTION_GAP = 42;
const SVG_PATH = path.resolve(__dirname, '../diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg');
const PNG_PATH = path.resolve(__dirname, '../diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.png');

const COLORS = {
  navy: '#0B1F4D',
  blue: '#1769E0',
  violet: '#6D4CE8',
  cyan: '#EAF3FF',
  lavender: '#F2EEFF',
  green: '#138A5B',
  orange: '#E97922',
  ink: '#17233D',
  muted: '#5D6B85',
  border: '#C9D7EC',
  white: '#FFFFFF',
  background: '#F5F8FD',
  code: '#0B1736'
};

const REQUIRED_TEXT = [
  '1. BỨC TRANH TỔNG THỂ',
  '2. HỆ THỐNG BẢNG GIÁ',
  '3. LOGIC GET MENU',
  '4. LOGIC ADD CART',
  '5. LOGIC SEND ORDER',
  '6. LOGIC APPLY DISCOUNT',
  '7. LOGIC TICKET RECOMPUTE',
  '8. KHI NÀO SERVICE NÀO ĐƯỢC GỌI?',
  '9. SÁU NGUYÊN TẮC NHỚ NHANH',
  'MenuPriceResolver',
  'CartItem.UnitPrice',
  'OrderItem.UnitPrice',
  'TicketItemSum',
  'RefundAmount',
  'BeginTime ≤ now < EndTime.',
  'ChoicePricePerUnit = Σ ExtraPrice × ModifierQuantity.',
  'LineTotal = LineSubtotal - TotalDiscountAmount + ServiceChargeAmount + VatAmount',
  'TicketRecomputeService lần hai',
  'GetMenu chỉ hiển thị giá, không snapshot.',
  'TicketRecompute không tìm lại bảng giá'
];

function escapeXml(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
}

function validateSvg(svg, requiredText = REQUIRED_TEXT) {
  for (const text of requiredText) {
    if (!svg.includes(escapeXml(text))) {
      throw new Error(`Missing required text: ${text}`);
    }
  }
}

function wrapWords(text, maxChars) {
  const words = String(text).trim().split(/\s+/);
  const lines = [];
  let line = '';
  for (const word of words) {
    const candidate = line ? `${line} ${word}` : word;
    if (line && candidate.length > maxChars) {
      lines.push(line);
      line = word;
    } else {
      line = candidate;
    }
  }
  if (line) lines.push(line);
  return lines;
}

function roundedRect(x, y, width, height, {
  fill = COLORS.white,
  stroke = COLORS.border,
  strokeWidth = 3,
  radius = 28
} = {}) {
  return `<rect x="${x}" y="${y}" width="${width}" height="${height}" rx="${radius}" fill="${fill}" stroke="${stroke}" stroke-width="${strokeWidth}"/>`;
}

function svgText(lines, x, y, {
  fontSize = 34,
  lineHeight = 48,
  fill = COLORS.ink,
  weight = 400,
  family = "Arial, 'DejaVu Sans', sans-serif",
  anchor = 'start'
} = {}) {
  const tspans = lines.map((line, index) =>
    `<tspan x="${x}" dy="${index === 0 ? 0 : lineHeight}">${escapeXml(line)}</tspan>`
  ).join('');
  return `<text x="${x}" y="${y}" font-family="${family}" font-size="${fontSize}" font-weight="${weight}" fill="${fill}" text-anchor="${anchor}">${tspans}</text>`;
}

class Block {
  constructor(width, x = 0, y = 0) {
    this.width = width;
    this.x = x;
    this.y = y;
    this.parts = [];
  }

  spacer(height = 24) {
    this.y += height;
  }

  heading(text, { color = COLORS.blue, size = 38 } = {}) {
    this.parts.push(svgText([text], this.x, this.y + size, {
      fontSize: size,
      lineHeight: size + 10,
      fill: color,
      weight: 700
    }));
    this.y += size + 24;
  }

  paragraph(text, {
    size = 32,
    lineHeight = 46,
    color = COLORS.ink,
    weight = 400,
    maxChars,
    gap = 18
  } = {}) {
    const chars = maxChars || Math.max(28, Math.floor(this.width / (size * 0.56)));
    const lines = wrapWords(text, chars);
    this.parts.push(svgText(lines, this.x, this.y + size, {
      fontSize: size,
      lineHeight,
      fill: color,
      weight
    }));
    this.y += size + Math.max(0, lines.length - 1) * lineHeight + gap;
  }

  bullets(items, options = {}) {
    const size = options.size || 31;
    const lineHeight = options.lineHeight || 44;
    const color = options.color || COLORS.ink;
    const gap = options.gap ?? 12;
    for (const item of items) {
      const chars = options.maxChars || Math.max(24, Math.floor((this.width - 42) / (size * 0.56)));
      const lines = wrapWords(item, chars);
      this.parts.push(`<circle cx="${this.x + 9}" cy="${this.y + 21}" r="6" fill="${options.bulletColor || COLORS.blue}"/>`);
      this.parts.push(svgText(lines, this.x + 32, this.y + size, {
        fontSize: size,
        lineHeight,
        fill: color,
        weight: options.weight || 400
      }));
      this.y += size + Math.max(0, lines.length - 1) * lineHeight + gap;
    }
  }

  note(text, { accent = COLORS.orange, fill = '#FFF7EF' } = {}) {
    const inner = new Block(this.width - 68, this.x + 48, 0);
    inner.paragraph(text, { size: 30, lineHeight: 43, weight: 600, gap: 0 });
    const height = Math.max(78, inner.y + 34);
    this.parts.push(roundedRect(this.x, this.y, this.width, height, { fill, stroke: accent, strokeWidth: 3, radius: 18 }));
    this.parts.push(`<rect x="${this.x}" y="${this.y}" width="12" height="${height}" rx="6" fill="${accent}"/>`);
    this.parts.push(`<g transform="translate(0 ${this.y + 15})">${inner.parts.join('')}</g>`);
    this.y += height + 20;
  }

  code(lines, { title, accent = COLORS.violet } = {}) {
    const lineHeight = 43;
    const titleHeight = title ? 62 : 0;
    const height = 42 + titleHeight + lines.length * lineHeight;
    this.parts.push(roundedRect(this.x, this.y, this.width, height, {
      fill: COLORS.code,
      stroke: accent,
      strokeWidth: 3,
      radius: 20
    }));
    if (title) {
      this.parts.push(svgText([title], this.x + 30, this.y + 42, {
        fontSize: 30,
        lineHeight: 42,
        fill: '#9EC5FF',
        weight: 700,
        family: "Menlo, Consolas, 'DejaVu Sans Mono', monospace"
      }));
    }
    this.parts.push(svgText(lines, this.x + 30, this.y + 38 + titleHeight, {
      fontSize: 28,
      lineHeight,
      fill: '#F4F7FF',
      family: "Menlo, Consolas, 'DejaVu Sans Mono', monospace"
    }));
    this.y += height + 22;
  }

  flow(items, { accent = COLORS.blue, columns = items.length } = {}) {
    const gap = 24;
    const rows = Math.ceil(items.length / columns);
    const cellWidth = (this.width - gap * (columns - 1)) / columns;
    const cellHeight = 132;
    for (let row = 0; row < rows; row += 1) {
      const rowItems = items.slice(row * columns, row * columns + columns);
      for (let col = 0; col < rowItems.length; col += 1) {
        const item = rowItems[col];
        const x = this.x + col * (cellWidth + gap);
        const y = this.y + row * (cellHeight + 26);
        this.parts.push(roundedRect(x, y, cellWidth, cellHeight, {
          fill: '#F8FBFF', stroke: accent, strokeWidth: 3, radius: 22
        }));
        const lines = wrapWords(item, Math.max(14, Math.floor(cellWidth / 20)));
        this.parts.push(svgText(lines, x + cellWidth / 2, y + 52, {
          fontSize: 27,
          lineHeight: 36,
          fill: COLORS.navy,
          weight: 700,
          anchor: 'middle'
        }));
        if (col < rowItems.length - 1) {
          const ax = x + cellWidth + 5;
          const ay = y + cellHeight / 2;
          this.parts.push(`<path d="M ${ax} ${ay} H ${ax + gap - 10}" stroke="${accent}" stroke-width="7" marker-end="url(#arrowhead)"/>`);
        }
      }
    }
    this.y += rows * cellHeight + Math.max(0, rows - 1) * 26 + 22;
  }

  columns(leftRenderer, rightRenderer, { gap = 30, leftRatio = 0.5, fill = '#FAFCFF' } = {}) {
    const leftWidth = Math.floor((this.width - gap) * leftRatio);
    const rightWidth = this.width - gap - leftWidth;
    const left = new Block(leftWidth - 56, this.x + 28, 0);
    const right = new Block(rightWidth - 56, this.x + leftWidth + gap + 28, 0);
    leftRenderer(left);
    rightRenderer(right);
    const height = Math.max(left.y, right.y) + 48;
    this.parts.push(roundedRect(this.x, this.y, leftWidth, height, { fill, stroke: COLORS.border, radius: 22 }));
    this.parts.push(roundedRect(this.x + leftWidth + gap, this.y, rightWidth, height, { fill, stroke: COLORS.border, radius: 22 }));
    this.parts.push(`<g transform="translate(0 ${this.y + 22})">${left.parts.join('')}</g>`);
    this.parts.push(`<g transform="translate(0 ${this.y + 22})">${right.parts.join('')}</g>`);
    this.y += height + 22;
  }

  table(headers, rows, widths, { headerFill = COLORS.navy, size = 27 } = {}) {
    const rowPadding = 18;
    let y = this.y;
    const renderRow = (cells, isHeader) => {
      const wrapped = cells.map((cell, index) => wrapWords(cell, Math.max(10, Math.floor(widths[index] / (size * 0.56)))));
      const lines = Math.max(...wrapped.map(value => value.length));
      const height = Math.max(62, lines * 38 + rowPadding * 2);
      let x = this.x;
      cells.forEach((cell, index) => {
        this.parts.push(`<rect x="${x}" y="${y}" width="${widths[index]}" height="${height}" fill="${isHeader ? headerFill : (rows.indexOf(cells) % 2 === 0 ? '#F8FBFF' : '#EEF4FC')}" stroke="${COLORS.border}" stroke-width="2"/>`);
        this.parts.push(svgText(wrapped[index], x + 16, y + rowPadding + size, {
          fontSize: size,
          lineHeight: 38,
          fill: isHeader ? COLORS.white : COLORS.ink,
          weight: isHeader ? 700 : 400
        }));
        x += widths[index];
      });
      y += height;
    };
    renderRow(headers, true);
    rows.forEach(row => renderRow(row, false));
    this.y = y + 22;
  }
}

function section(number, title, accent, renderBody) {
  const body = new Block(CONTENT_WIDTH - 72, 36, 0);
  renderBody(body);
  const headerHeight = 92;
  const height = headerHeight + body.y + 48;
  const parts = [
    roundedRect(0, 0, CONTENT_WIDTH, height, { fill: COLORS.white, stroke: accent, strokeWidth: 4, radius: 30 }),
    `<path d="M 0 30 Q 0 0 30 0 H ${CONTENT_WIDTH - 30} Q ${CONTENT_WIDTH} 0 ${CONTENT_WIDTH} 30 V ${headerHeight} H 0 Z" fill="${accent}"/>`,
    `<circle cx="58" cy="46" r="34" fill="${COLORS.white}" opacity="0.98"/>`,
    svgText([String(number)], 58, 58, { fontSize: 34, fill: accent, weight: 800, anchor: 'middle' }),
    svgText([`${number}. ${title}`], 112, 61, { fontSize: 40, fill: COLORS.white, weight: 800 }),
    `<g transform="translate(0 ${headerHeight + 28})">${body.parts.join('')}</g>`
  ];
  return { svg: parts.join(''), height };
}

function renderOverview() {
  return section(1, 'BỨC TRANH TỔNG THỂ', COLORS.blue, block => {
    block.paragraph('Hai lớp chạy song song: một lớp đọc cấu hình để hiển thị/chụp giá và một lớp dùng snapshot giao dịch để tính tiền chính thức.', {
      size: 32, color: COLORS.muted, weight: 600
    });
    block.flow([
      'CẤU HÌNH ERP\nPriceTable → Variant → Entry',
      'GET MENU\nResolver → Base + Display',
      'ADD CART\nResolve lại → CartItem',
      'SEND ORDER\nCartItem → OrderItem',
      'AUTO DISCOUNT\nGắn DiscountPolicyId',
      'RECOMPUTE\nOrderItem → Ticket totals'
    ].map(item => item.replaceAll('\n', ' · ')), { columns: 3 });
    block.code([
      'Giá cấu hình → BasePrice → CartItem.UnitPrice',
      '              → OrderItem.UnitPrice → TicketItemSum → Ticket'
    ], { title: 'DÒNG SNAPSHOT GIÁ', accent: COLORS.blue });
    block.note('Điểm nhớ: sau khi đã thành OrderItem, hệ thống không quay lại PriceTable/PriceVariant/PriceEntry để lấy giá mới.', {
      accent: COLORS.orange
    });
  });
}

function renderPriceTables() {
  return section(2, 'HỆ THỐNG BẢNG GIÁ', COLORS.violet, block => {
    block.columns(left => {
      left.heading('Cấu trúc dữ liệu', { color: COLORS.violet });
      left.code([
        'PriceTable',
        '└── PriceVariant',
        '    ├── Khung giờ',
        '    ├── Ngày trong tuần',
        '    ├── Khu áp dụng',
        '    └── PriceEntry',
        '        ├── Item',
        '        ├── Price',
        '        └── IsVatIncluded'
      ], { accent: COLORS.violet });
    }, right => {
      right.heading('Bước 1 — Chọn một PriceTable', { color: COLORS.violet });
      right.bullets([
        'IsActive = true.',
        'BeginDate ≤ ngày hiện tại hoặc null.',
        'EndDate ≥ ngày hiện tại hoặc null.'
      ]);
      right.heading('Nếu nhiều bảng cùng hiệu lực', { color: COLORS.violet, size: 32 });
      right.bullets([
        '1. Bảng có BeginDate.',
        '2. BeginDate mới nhất.',
        '3. CreatedAt mới nhất.'
      ], { bulletColor: COLORS.violet });
    }, { leftRatio: 0.44, fill: '#FBFAFF' });

    block.columns(left => {
      left.heading('Bước 2 — Lọc PriceVariant', { color: COLORS.blue });
      left.bullets([
        'Variant active và thuộc đúng PriceTable đã chọn.',
        'Khớp khung giờ: BeginTime ≤ now < EndTime.',
        'Khớp DayMask của ngày hiện tại.',
        'AppliesToAllAreas hoặc có mapping đến Area của bàn.'
      ]);
      left.note('EndTime là exclusive: thời điểm đúng bằng EndTime không còn thuộc variant.', {
        accent: COLORS.blue, fill: COLORS.cyan
      });
    }, right => {
      right.heading('Bước 3 — Tính specificity', { color: COLORS.blue });
      right.bullets([
        'Có điều kiện thời gian: +1.',
        'Có điều kiện ngày: +1.',
        'Chỉ định khu cụ thể: +1.'
      ]);
      right.note('Chọn Spec cao nhất. Nếu hòa Spec thì chọn PriceVariant có CreatedAt mới nhất.', {
        accent: COLORS.violet, fill: COLORS.lavender
      });
    }, { leftRatio: 0.52 });

    block.heading('Ví dụ ưu tiên variant', { color: COLORS.violet });
    block.table(
      ['Variant', 'Thời gian', 'Ngày', 'Khu cụ thể', 'Spec'],
      [
        ['Giá mặc định', '0', '0', '0', '0'],
        ['Giá khu VIP', '0', '0', '1', '1'],
        ['Giá tối khu VIP', '1', '0', '1', '2'],
        ['Giá cuối tuần tối khu VIP', '1', '1', '1', '3']
      ],
      [770, 340, 280, 420, 326],
      { headerFill: COLORS.violet, size: 27 }
    );

    block.columns(left => {
      left.heading('IsVatIncluded = true', { color: COLORS.green });
      left.code([
        'RawPrice = giá đã bao gồm VAT',
        'BasePrice = RawPrice / (1 + VAT%)',
        'DisplayPrice = RawPrice'
      ], { accent: COLORS.green });
    }, right => {
      right.heading('IsVatIncluded = false', { color: COLORS.orange });
      right.code([
        'RawPrice = giá chưa VAT',
        'BasePrice = RawPrice',
        'DisplayPrice = RawPrice × (1 + VAT%)'
      ], { accent: COLORS.orange });
    });

    block.note('BasePrice là giá chưa VAT dùng để snapshot vào giao dịch. DisplayPrice là giá hiển thị đã VAT nhưng chưa gồm Service Charge.', {
      accent: COLORS.orange
    });
  });
}

function renderGetMenu() {
  return section(3, 'LOGIC GET MENU', COLORS.blue, block => {
    block.flow([
      'Cashier chọn bàn',
      'Lấy Area',
      'Category + Item active',
      'MenuPriceResolver',
      'Tồn kho + Area lock',
      'Trả menu'
    ], { columns: 3 });

    block.heading('Thứ tự backend xử lý', { color: COLORS.blue });
    block.columns(left => {
      left.bullets([
        '1. Đọc bàn và khu của bàn.',
        '2. Đọc category hiển thị trong khu và bổ sung ancestor còn thiếu.',
        '3. Đọc item active thuộc các category đó.',
        '4. Gọi MenuPriceResolver bằng AreaId, thời gian hiện tại và danh sách ItemId.'
      ], { bulletColor: COLORS.blue });
    }, right => {
      right.bullets([
        '5. Chuyển RawPrice thành BasePrice và DisplayPrice.',
        '6. Kiểm tra CurrentQty − ReservedQty, ItemAreaLock và khóa component/modifier của set menu.',
        '7. Trả category, item, giá, availability và set-menu specifications về cashier.'
      ], { bulletColor: COLORS.violet });
    });

    block.code([
      'Request context: Table → AreaId + Current time + ItemIds',
      'Shared service:  MenuPriceResolver.ResolveAsync(...)',
      'Result:          RawPrice → MenuPricing → BasePrice + DisplayPrice'
    ], { title: 'PRICE RESOLUTION', accent: COLORS.blue });

    block.note('Item không có PriceEntry phù hợp sẽ không xuất hiện trên menu. GetMenu chỉ đọc dữ liệu và không ghi database.', {
      accent: COLORS.orange
    });
  });
}

function renderAddCart() {
  return section(4, 'LOGIC ADD CART', COLORS.green, block => {
    block.flow([
      'Client chọn món',
      'Backend resolve giá lại',
      'Validate món / set menu',
      'Snapshot CartItem',
      'CartRecompute'
    ], { columns: 5, accent: COLORS.green });

    block.columns(left => {
      left.heading('1–3. Validation và resolve giá', { color: COLORS.green });
      left.bullets([
        'Ticket tồn tại, đang OPEN và người dùng giữ table operation lock.',
        'Item active và không bị khóa tại Area của ticket.',
        'Backend gọi lại MenuPriceResolver bằng ticket.AreaId và thời gian hiện tại.',
        'Backend không tin giá frontend. Không còn giá phù hợp → ItemNotPriced.'
      ], { bulletColor: COLORS.green });
    }, right => {
      right.heading('4. Validate set menu', { color: COLORS.violet });
      right.bullets([
        'Main component bắt buộc và choice category membership.',
        'MinChoice / MaxChoice.',
        'Modifier membership và Min/Max quantity.',
        'Component/modifier có bị khóa tại khu hay không.',
        'ChoicePricePerUnit = Σ ExtraPrice × ModifierQuantity.'
      ], { bulletColor: COLORS.violet });
    }, { leftRatio: 0.5 });

    block.heading('5–6. Draft Order và merge rules', { color: COLORS.blue });
    block.table(
      ['Trường hợp', 'Cách xử lý'],
      [
        ['Món thường, không ghi chú', 'Có thể gộp theo ItemId.'],
        ['Set menu', 'Chỉ gộp nếu toàn bộ main component, choice và modifier giống nhau.'],
        ['Có ghi chú', 'Tạo một CartItem riêng.'],
        ['Món thường đã có trong draft', 'Khi gộp thêm có thể giữ UnitPrice snapshot cũ dù variant vừa thay đổi.']
      ],
      [720, 1416],
      { headerFill: COLORS.green, size: 28 }
    );

    block.columns(left => {
      left.heading('7. Snapshot vào CartItem', { color: COLORS.green });
      left.code([
        'CartItem.UnitPrice = BasePrice',
        'CartItem.ChoicePricePerUnit',
        'CartItem.VatPercent',
        'CartItem.ServiceChargePercent',
        'CartItem.ServiceChargeVatPercent'
      ], { accent: COLORS.green });
    }, right => {
      right.heading('8. CartRecompute', { color: COLORS.blue });
      right.bullets([
        'Tính LineSubtotal, Service Charge, VAT item, VAT SC, VAT tổng và LineTotal cho draft.',
        'LineDiscountPercent và TicketDiscountPercent của draft luôn bằng 0.',
        'Add cart chưa thay đổi tổng tiền chính thức của Ticket; Ticket chỉ tổng hợp OrderItem đã gửi.'
      ], { bulletColor: COLORS.blue });
    });
  });
}

function renderSendOrder() {
  return section(5, 'LOGIC SEND ORDER', COLORS.orange, block => {
    block.flow([
      'Draft CartItem',
      'Validate lần cuối',
      'Snapshot routing',
      'Tạo OrderItem',
      'TicketRecompute #1',
      'Auto discount + Recompute #2'
    ], { columns: 3, accent: COLORS.orange });

    block.columns(left => {
      left.heading('1. Validation trước khi gửi', { color: COLORS.orange });
      left.bullets([
        'Ticket OPEN, Order DRAFT và caller giữ table operation lock.',
        'Item chính và component set menu không bị khóa tại Area.',
        'Low-stock gate kiểm tra tồn khả dụng trước khi gửi.',
        'Partial send giữ batch hiện tại cho dòng gửi ngay và chuyển dòng còn lại sang draft mới.'
      ], { bulletColor: COLORS.orange });
    }, right => {
      right.heading('2–3. Snapshot giao dịch', { color: COLORS.violet });
      right.bullets([
        'Snapshot kitchen station cho item chính và từng set component.',
        'Copy Quantity, UnitPrice, ChoicePricePerUnit, VAT, SC và SC VAT.',
        'Copy ItemName, UomName, set-menu details và original refund link nếu có.',
        'Tạo OrderItem.Status = PENDING.'
      ], { bulletColor: COLORS.violet });
    });

    block.heading('4–5. Commit batch gửi và tính ticket lần đầu', { color: COLORS.blue });
    block.bullets([
      'Xóa các CartItem đã gửi; Order chuyển sang SENT.',
      'Enqueue kitchen print jobs từ các OrderItem vừa tạo.',
      'TicketRecompute lần 1 tính lại ticket từ toàn bộ OrderItem hiện tại.'
    ], { bulletColor: COLORS.blue });

    block.columns(left => {
      left.heading('6. Auto discount selection', { color: COLORS.orange });
      left.bullets([
        'Đọc policy IsActive = true và IsAutoApply = true.',
        'Nếu Ticket.IsDiscountManual = true thì bỏ qua auto apply.',
        'Evaluate điều kiện theo Ticket.Subtotal, Area và item buckets.',
        'Trong policy và giữa các policy: chọn DiscountValue raw lớn nhất.'
      ], { bulletColor: COLORS.orange });
    }, right => {
      right.heading('7. Recompute lần hai', { color: COLORS.green });
      right.bullets([
        'Gắn policy thắng vào Ticket.DiscountPolicyId.',
        'TicketRecompute lần 2 chuyển policy thành line/ticket percent và tính lại tiền.',
        'Nếu không có auto policy match thì không có lần recompute thứ hai.'
      ], { bulletColor: COLORS.green });
    });

    block.note('Caveat: current auto selection so sánh raw DiscountValue, không so lợi ích tiền thực tế. Tránh để policy % và FIXED khác đơn vị cùng match một ticket.', {
      accent: COLORS.orange
    });
  });
}

function renderDiscount() {
  return section(6, 'LOGIC APPLY DISCOUNT', COLORS.violet, block => {
    block.columns(left => {
      left.heading('AUTO DISCOUNT', { color: COLORS.orange });
      left.flow([
        'SendOrder',
        'Recompute #1',
        'Evaluate auto policies',
        'Chọn policy',
        'Recompute #2'
      ], { columns: 1, accent: COLORS.orange });
      left.note('Auto selection chỉ chạy trong SendOrder và không override khi IsDiscountManual = true.', {
        accent: COLORS.orange
      });
    }, right => {
      right.heading('MANUAL DISCOUNT', { color: COLORS.violet });
      right.flow([
        'Cashier chọn policy',
        'Validate điều kiện',
        'Gắn DiscountPolicyId',
        'IsDiscountManual = true',
        'TicketRecompute'
      ], { columns: 1, accent: COLORS.violet });
      right.note('Ticket đã có DiscountPolicyId → AlreadyApplied. Phải remove discount cũ trước khi apply policy khác.', {
        accent: COLORS.violet, fill: COLORS.lavender
      });
    }, { leftRatio: 0.5, fill: '#FBFAFF' });

    block.heading('Điều kiện chung của manual apply', { color: COLORS.blue });
    block.bullets([
      'Ticket đang OPEN và caller giữ table operation lock.',
      'Policy active, đúng ngày trong tuần và đúng Area nếu condition giới hạn khu.',
      'Ticket hoặc item đạt threshold tương ứng.',
      'Mỗi ticket chỉ gắn một DiscountPolicyId tại một thời điểm.'
    ], { bulletColor: COLORS.blue });

    block.table(
      ['Apply type', 'Điều kiện', 'Kết quả resolver'],
      [
        ['TICKET_THRESHOLD', 'Ticket.Subtotal ≥ ThresholdAmount', 'TicketDiscountPercent > 0; LineDiscountPercent = 0.'],
        ['QUANTITY_ITEM', 'NetQuantity của Item ≥ QuantityThreshold', 'LineDiscountPercent > 0 cho item match; TicketDiscountPercent = 0.']
      ],
      [500, 750, 886],
      { headerFill: COLORS.violet, size: 27 }
    );

    block.columns(left => {
      left.heading('FIXED ở ticket-level', { color: COLORS.orange });
      left.code([
        'Percent = FixedAmount',
        '          / TicketSubtotal × 100'
      ], { accent: COLORS.orange });
    }, right => {
      right.heading('FIXED ở item-level', { color: COLORS.green });
      right.code([
        'Percent = FixedAmount',
        '          / MatchedItemSubtotal × 100'
      ], { accent: COLORS.green });
    });

    block.note('Percent sau chuyển đổi được giới hạn tối đa 100%. Policy cha quyết định DiscountType; condition quyết định apply type và phạm vi match.', {
      accent: COLORS.blue, fill: COLORS.cyan
    });
  });
}

function renderTicketRecompute() {
  return section(7, 'LOGIC TICKET RECOMPUTE', COLORS.navy, block => {
    block.flow([
      'Đọc OrderItem',
      'Re-evaluate policy đang gắn',
      'Tính từng dòng',
      'Rebuild TicketItemSum',
      'Cộng Ticket header'
    ], { columns: 5, accent: COLORS.navy });

    block.columns(left => {
      left.heading('1. Nguồn dòng tính tiền', { color: COLORS.navy });
      left.code([
        'TicketId đúng',
        'Status != Cancelled',
        'Quantity != 0'
      ], { accent: COLORS.blue });
      left.paragraph('OrderItem là nguồn sự thật của bill đã gửi; CartItem draft không được cộng vào Ticket.', {
        size: 30, color: COLORS.muted, weight: 600
      });
    }, right => {
      right.heading('2. Re-evaluate attached policy', { color: COLORS.violet });
      right.bullets([
        'Chỉ load DiscountPolicyId đang gắn; không tự chọn policy tốt hơn.',
        'Policy không active hoặc không còn đạt điều kiện → xóa DiscountPolicyId.',
        'Ticket-level gán TicketDiscountPercent; item-level gán LineDiscountPercent cho item match.',
        'Net quantity của item ≤ 0 → cả hai discount percent bằng 0.'
      ], { bulletColor: COLORS.violet });
    }, { leftRatio: 0.42 });

    block.heading('3. Công thức tính một OrderItem', { color: COLORS.navy });
    block.code([
      'Giá hiệu dụng = UnitPrice + ChoicePricePerUnit',
      'LineSubtotal = Quantity × Giá hiệu dụng',
      '',
      'LineDiscountRaw = LineSubtotal × LineDiscountPercent / 100',
      'TicketDiscountRaw = LineSubtotal × TicketDiscountPercent / 100',
      '',
      'Nếu |LineDiscountRaw| >= |TicketDiscountRaw|:',
      '    LineDiscountAmount = round(LineDiscountRaw)',
      '    TicketDiscountAmount = 0',
      'Ngược lại:',
      '    LineDiscountAmount = 0',
      '    TicketDiscountAmount = round(TicketDiscountRaw)',
      '',
      'TotalDiscountAmount = LineDiscountAmount + TicketDiscountAmount',
      'ServiceChargeAmount = LineSubtotal × ServiceChargePercent / 100',
      'VatItemAmount = (LineSubtotal - TotalDiscountAmount) × VatPercent / 100',
      'VatScAmount = ServiceChargeAmount × ServiceChargeVatPercent / 100',
      'VatAmount = VatItemAmount + VatScAmount',
      'LineTotal = LineSubtotal - TotalDiscountAmount + ServiceChargeAmount + VatAmount'
    ], { title: 'PRICING CALCULATOR — THỨ TỰ CHÍNH XÁC', accent: COLORS.violet });

    block.note('Trong flow policy hiện tại, DiscountResolver thông thường chỉ trả một trong hai loại: line-level hoặc ticket-level. Phép so sánh max trong PricingCalculator là lớp bảo vệ.', {
      accent: COLORS.orange
    });

    block.columns(left => {
      left.heading('4. Ghi lại calculated fields', { color: COLORS.green });
      left.bullets([
        'LineSubtotal.',
        'LineDiscountAmount và TicketDiscountAmount.',
        'TotalDiscountAmount.',
        'ServiceChargeAmount.',
        'VatItemAmount, VatScAmount và VatAmount.',
        'LineTotal.'
      ], { bulletColor: COLORS.green });
      left.note('UnitPrice không được resolve lại trong TicketRecompute.', {
        accent: COLORS.green, fill: '#EFFAF5'
      });
    }, right => {
      right.heading('5. Rebuild TicketItemSum', { color: COLORS.blue });
      right.paragraph('Các dòng được group theo đủ các dimension sau:', { size: 30, weight: 600 });
      right.bullets([
        'Item và UOM.',
        'UnitPrice và ChoicePricePerUnit.',
        'LineDiscountPercent và TicketDiscountPercent.',
        'VAT, ServiceCharge và ServiceChargeVAT.'
      ], { bulletColor: COLORS.blue });
      right.note('Cùng một item nhưng khác giá hoặc discount sẽ nằm ở bucket khác nhau. Bucket có net quantity bằng 0 bị loại.', {
        accent: COLORS.blue, fill: COLORS.cyan
      });
    });

    block.heading('6. Tính Ticket header', { color: COLORS.navy });
    block.code([
      'Ticket.Subtotal            = Σ LineSubtotal',
      'Ticket.LineDiscountTotal   = Σ LineDiscountAmount',
      'Ticket.TicketDiscountTotal = Σ TicketDiscountAmount',
      'Ticket.DiscountAmount      = tổng hai loại discount',
      'Ticket.ServiceChargeAmount = Σ ServiceChargeAmount',
      'Ticket.VatAmount           = Σ VatAmount',
      'Ticket.TotalAmount         = Σ LineTotal',
      'Ticket.RoundingAdjustment  = chênh lệch làm tròn',
      'Ticket.RefundAmount        = max(0, PaidAmount - TotalAmount)'
    ], { title: 'HEADER TOTALS', accent: COLORS.blue });

    block.note('TicketRecompute không resolve lại PriceTable/PriceVariant/PriceEntry và không tìm auto policy mới. Nó chỉ tính lại từ OrderItem snapshot và policy đang gắn.', {
      accent: COLORS.orange
    });
  });
}

function renderTriggerMatrix() {
  return section(8, 'KHI NÀO SERVICE NÀO ĐƯỢC GỌI?', COLORS.blue, block => {
    block.table(
      ['Thao tác', 'Service / chuỗi xử lý'],
      [
        ['Get menu', 'MenuPriceResolver'],
        ['Add cart', 'MenuPriceResolver → CartRecomputeService'],
        ['Update cart', 'CartRecomputeService'],
        ['Remove cart', 'CartRecomputeService'],
        ['Add refund line vào draft', 'CartRecomputeService'],
        ['Send order', 'TicketRecomputeService'],
        ['Auto discount sau send', 'TicketRecomputeService lần hai'],
        ['Apply manual discount', 'TicketRecomputeService'],
        ['Remove discount', 'TicketRecomputeService'],
        ['Cancel order item', 'TicketRecomputeService'],
        ['Merge ticket', 'Recompute ticket nguồn và ticket đích'],
        ['Split ticket', 'Recompute ticket nguồn và ticket đích'],
        ['Transfer table', 'Recompute nếu Service Charge thay đổi']
      ],
      [760, 1376],
      { headerFill: COLORS.blue, size: 29 }
    );
  });
}

function renderPrinciples() {
  return section(9, 'SÁU NGUYÊN TẮC NHỚ NHANH', COLORS.orange, block => {
    const principles = [
      ['01', 'GetMenu chỉ hiển thị giá, không snapshot.'],
      ['02', 'AddCart resolve giá lại từ backend, không tin giá frontend.'],
      ['03', 'CartItem.UnitPrice và OrderItem.UnitPrice là BasePrice, tức giá chưa VAT.'],
      ['04', 'SendOrder là thời điểm biến draft thành giao dịch chính thức.'],
      ['05', 'Thay đổi bảng giá không làm đổi giá của OrderItem đã gửi.'],
      ['06', 'TicketRecompute không tìm lại bảng giá và không chọn auto policy mới; nó chỉ tính lại từ snapshot và policy đang gắn.']
    ];
    block.table(['#', 'Nguyên tắc'], principles, [180, 1956], { headerFill: COLORS.orange, size: 30 });
    block.code([
      'Price config → BasePrice → CartItem.UnitPrice',
      '             → OrderItem.UnitPrice → TicketItemSum → Ticket'
    ], { title: 'MENTAL MODEL CUỐI CÙNG', accent: COLORS.orange });
  });
}

function renderCheatsheet() {
  const body = [];
  let y = 0;
  const sections = [
    renderOverview(),
    renderPriceTables(),
    renderGetMenu(),
    renderAddCart(),
    renderSendOrder(),
    renderDiscount(),
    renderTicketRecompute(),
    renderTriggerMatrix(),
    renderPrinciples()
  ];
  for (const rendered of sections) {
    body.push(`<g transform="translate(${PAGE_PADDING} ${y})">${rendered.svg}</g>`);
    y += rendered.height + SECTION_GAP;
  }

  const headerHeight = 330;
  const totalHeight = headerHeight + y + PAGE_PADDING;
  return `<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="${WIDTH}" height="${totalHeight}" viewBox="0 0 ${WIDTH} ${totalHeight}">
  <defs>
    <filter id="shadow" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="8" stdDeviation="14" flood-color="#0B1F4D" flood-opacity="0.10"/></filter>
    <marker id="arrowhead" markerWidth="12" markerHeight="12" refX="10" refY="6" orient="auto"><path d="M 0 0 L 12 6 L 0 12 Z" fill="${COLORS.blue}"/></marker>
  </defs>
  <rect width="${WIDTH}" height="${totalHeight}" fill="${COLORS.background}"/>
  <rect x="0" y="0" width="${WIDTH}" height="24" fill="${COLORS.blue}"/>
  ${svgText(['PRICING & TÍNH TIỀN — FULL CHEATSHEET'], WIDTH / 2, 128, { fontSize: 70, fill: COLORS.navy, weight: 800, anchor: 'middle' })}
  ${svgText(['Thứ tự xử lý thực tế trong backend RPOM'], WIDTH / 2, 192, { fontSize: 34, fill: COLORS.muted, weight: 600, anchor: 'middle' })}
  ${svgText(['BẢNG GIÁ → GET MENU → ADD CART → SEND ORDER → DISCOUNT → TICKET RECOMPUTE'], WIDTH / 2, 254, { fontSize: 29, fill: COLORS.violet, weight: 700, anchor: 'middle' })}
  <g transform="translate(0 ${headerHeight})">${body.join('')}</g>
</svg>`;
}

async function main() {
  const svg = renderCheatsheet();
  validateSvg(svg);
  fs.mkdirSync(path.dirname(SVG_PATH), { recursive: true });
  fs.writeFileSync(SVG_PATH, svg, 'utf8');

  await sharp(Buffer.from(svg), { limitInputPixels: false })
    .flatten({ background: COLORS.background })
    .png({ compressionLevel: 9, adaptiveFiltering: true })
    .toFile(PNG_PATH);

  const metadata = await sharp(PNG_PATH, { limitInputPixels: false }).metadata();
  if (metadata.width !== WIDTH || !metadata.height || metadata.height < 8000) {
    throw new Error(`Unexpected PNG size: ${metadata.width}x${metadata.height}`);
  }

  console.log(`Generated ${SVG_PATH}`);
  console.log(`Generated ${PNG_PATH} (${metadata.width}x${metadata.height})`);
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
