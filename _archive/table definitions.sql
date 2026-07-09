SELECT * FROM dbo.RESCOUNTERCREATE TABLE [dbo].[RESCOUNTER]
(
[RECT_AUTOID] [int] NOT NULL IDENTITY(1, 1),
[RECT_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RECT_NAME1] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RECT_NAME2] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RECT_NOTE] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RECT_ISACTIVE] [bit] NOT NULL CONSTRAINT [DF_RESCOUNTER_RECT_ISACTIVE] DEFAULT ((1)),
[RECT_ROWVERSION] [timestamp] NOT NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESCOUNTER] ADD CONSTRAINT [PK_RESCOUNTER] PRIMARY KEY CLUSTERED ([RECT_AUTOID]) ON [PRIMARY]
GO


SELECT * FROM RESAREA
CREATE TABLE [dbo].[RESAREA]
(
[REA_AUTOID] [int] NOT NULL IDENTITY(1, 1),
[REA_NAME] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[REA_NAME1] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REA_NAME2] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REA_DESCRIPTION] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REA_PARENTID] [int] NULL,
[ORG_AUTOID] [int] NOT NULL,
[RBT_AUTOID] [int] NOT NULL,
[REA_ISTABLEMAP] [bit] NOT NULL CONSTRAINT [DF_RESAREA_REA_ISTABLEMAP] DEFAULT ((1)),
[REA_MAPNUMBER] [smallint] NULL,
[REA_DISPLAYORDER] [smallint] NULL,
[REA_ISACTIVE] [bit] NOT NULL CONSTRAINT [DF_RESAREA_REA_ISACTIVE] DEFAULT ((1)),
[REA_IMAGE] [image] NULL,
[REA_ROWVERSION] [timestamp] NULL,
[REA_PATH] [varchar] (500) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[REA_LEVEL] [smallint] NOT NULL,
[AreaSize] [int] NULL CONSTRAINT [DF__RESAREA__AreaSiz__0484FB9C] DEFAULT ((0)),
[MENUPATH] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESAREA] ADD CONSTRAINT [PK_RESAREA] PRIMARY KEY CLUSTERED ([REA_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESAREA] WITH NOCHECK ADD CONSTRAINT [FK_RESAREA_PUBOBJECTORG] FOREIGN KEY ([ORG_AUTOID]) REFERENCES [dbo].[PUBOBJECTORG] ([OBJ_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESAREA] WITH NOCHECK ADD CONSTRAINT [FK_RESAREA_RESAREA] FOREIGN KEY ([REA_PARENTID]) REFERENCES [dbo].[RESAREA] ([REA_AUTOID])
GO
ALTER TABLE [dbo].[RESAREA] WITH NOCHECK ADD CONSTRAINT [FK_RESAREA_RESBUSINESSTYPE] FOREIGN KEY ([RBT_AUTOID]) REFERENCES [dbo].[RESBUSINESSTYPE] ([RBT_AUTOID]) ON UPDATE CASCADE
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã nhóm của menu cha bắt đầu, để giới hạn các menu theo menu này', 'SCHEMA', N'dbo', 'TABLE', N'RESAREA', 'COLUMN', N'MENUPATH'
GO
SELECT * FROM dbo.RESTABLE
CREATE TABLE [dbo].[RESTABLE]
(
[RET_AUTOID] [int] NOT NULL IDENTITY(1, 1),
[RET_DEFINEID] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RET_NUMBERSEAT] [int] NOT NULL CONSTRAINT [DF_RESTABLE_RET_NUMBERSEAT] DEFAULT ((1)),
[RTT_AUTOID] [int] NULL,
[RET_DESCRIPTION] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REA_AUTOID] [int] NOT NULL,
[RET_LAYER] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RET_INCLINATION] [int] NULL,
[RET_BORDER] [int] NULL,
[RET_ISHIDE] [bit] NOT NULL CONSTRAINT [DF_RESTABLE_RET_ISHIDE] DEFAULT ((0)),
[RBT_AUTOID] [int] NULL,
[RET_COLORRGB] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RET_LONG] [decimal] (18, 5) NULL,
[RET_WIDTH] [decimal] (18, 5) NULL,
[RET_MAPNUMBER] [int] NULL,
[RET_COORDINATEX] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTABLE_RET_COORDINATEX] DEFAULT ((0)),
[RET_COORDINATEY] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTABLE_RET_COORDINATEY] DEFAULT ((0)),
[RET_TRANSPARENT] [int] NOT NULL CONSTRAINT [DF_RESTABLE_RET_TRANSPARENT] DEFAULT ((0)),
[RET_STYLE] [tinyint] NOT NULL CONSTRAINT [DF_RESTABLE_RET_STYLE] DEFAULT ((0)),
[RET_ISSMOKING] [bit] NOT NULL CONSTRAINT [DF_RESTABLE_RET_ISSMOKING] DEFAULT ((0)),
[RET_ISWINDOW] [bit] NOT NULL CONSTRAINT [DF_RESTABLE_RET_ISWINDOW] DEFAULT ((0)),
[RET_ISACTIVE] [bit] NOT NULL CONSTRAINT [DF_RESTABLE_RET_ISACTIVE] DEFAULT ((1)),
[RET_IMAGEURL] [nvarchar] (300) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RET_IMAGE] [image] NULL,
[RET_COORDINATEXDEFAULT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTABLE_RET_COORDINATEXDEFAULT] DEFAULT ((0)),
[RET_COORDINATEYDEFAULT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTABLE_RET_COORDINATEYDEFAULT] DEFAULT ((0)),
[RET_ROWVERSION] [timestamp] NOT NULL
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESTABLE] ADD CONSTRAINT [PK_RESTABLE] PRIMARY KEY CLUSTERED ([RET_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESTABLE] ADD CONSTRAINT [IX_RESTABLE] UNIQUE NONCLUSTERED ([RET_DEFINEID], [REA_AUTOID], [RBT_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESTABLE] WITH NOCHECK ADD CONSTRAINT [FK_RESTABLE_RESAREA] FOREIGN KEY ([REA_AUTOID]) REFERENCES [dbo].[RESAREA] ([REA_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTABLE] WITH NOCHECK ADD CONSTRAINT [FK_RESTABLE_RESBUSINESSTYPE] FOREIGN KEY ([RBT_AUTOID]) REFERENCES [dbo].[RESBUSINESSTYPE] ([RBT_AUTOID])
GO
ALTER TABLE [dbo].[RESTABLE] WITH NOCHECK ADD CONSTRAINT [FK_RESTABLE_RESTABLETYPE] FOREIGN KEY ([RTT_AUTOID]) REFERENCES [dbo].[RESTABLETYPE] ([RTT_AUTOID]) ON UPDATE CASCADE
GO
EXEC sp_addextendedproperty N'MS_Description', N'0: Vuông, 1: Tròn', 'SCHEMA', N'dbo', 'TABLE', N'RESTABLE', 'COLUMN', N'RET_STYLE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thuộc khu hút thuốc', 'SCHEMA', N'dbo', 'TABLE', N'RESTABLE', 'COLUMN', N'RET_ISSMOKING'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Gần khu cửa sổ', 'SCHEMA', N'dbo', 'TABLE', N'RESTABLE', 'COLUMN', N'RET_ISWINDOW'
GO

SELECT * FROM dbo.PUBITEMSCATEGORY
CREATE TABLE [dbo].[PUBITEMSCATEGORY]
(
[PIC_AUTOID] [smallint] NOT NULL IDENTITY(1, 1),
[PIC_NAME] [nvarchar] (150) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIC_DESCRIPTION] [nvarchar] (500) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIC_ISACTIVE] [bit] NULL,
[PIC_ISITEMS] [bit] NULL CONSTRAINT [DF_PUBITEMSCATEGORY_PIC_ISITEMS] DEFAULT ((1))
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBITEMSCATEGORY] ADD CONSTRAINT [PK_PUBITEMSCATEGORY] PRIMARY KEY CLUSTERED ([PIC_AUTOID]) ON [PRIMARY]
GO
SELECT * FROM dbo.PUBITEMS
CREATE TABLE [dbo].[PUBITEMS]
(
[PIT_AUTOID] [int] NOT NULL IDENTITY(1, 1),
[STUP_AUTOID] [smallint] NULL,
[CUR_AUTOID] [smallint] NULL,
[PIC_AUTOID] [smallint] NULL,
[BOM_AUTOID] [smallint] NULL,
[PK_AUTOID] [smallint] NULL,
[WH_AUTOID] [int] NULL,
[ITP_AUTOID] [smallint] NULL,
[PIT_UOMID1] [smallint] NULL,
[PIT_UOMID2] [smallint] NULL,
[PIT_ITEMNO] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_REFERENCEITEMNO] [varchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[PIT_NAME1] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_NAME2] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_TECHNICALPAR] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_POPRICETYPE] [smallint] NULL,
[ACC_WAREHOUSE] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_POSTOCKMINIMUM] [decimal] (18, 3) NULL,
[PIT_POSTOCKMAXIMUM] [decimal] (18, 3) NULL,
[PIT_POFORM] [smallint] NULL,
[PIT_POMADEIN] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_DESCRIPTION] [nvarchar] (1000) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_POPRICE] [decimal] (18, 3) NULL,
[ACC_POCOSTPRICE] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[ACC_ASSET] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_ISWARRANTY] [bit] NULL CONSTRAINT [DF__PUBITEMS__PIT_IS__161013DE] DEFAULT ((1)),
[ACC_POREDUCE] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_SOPRICE1] [decimal] (18, 3) NULL,
[PIT_SOPRICE2] [decimal] (18, 3) NULL,
[ACC_TURNOVER] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_ISSOWARRANRY] [bit] NULL,
[ACC_SORETURN] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[ACC_SOREDUCE] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_CREATEDATE] [datetime] NULL CONSTRAINT [DF_PUBITEMS_PIT_CREATEDATE] DEFAULT (getdate()),
[PIT_IMAGEURL] [nvarchar] (400) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_POPERREDUCE] [decimal] (4, 2) NULL,
[PIT_SOPERREDUCE] [decimal] (4, 2) NULL,
[ACC_LOCALTURNOVER] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[ACC_PORETURN] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_ISITEM] [bit] NULL CONSTRAINT [DF_PUBITEMS_PIT_ISITEM] DEFAULT ((1)),
[PIT_ISTWOUOM] [bit] NULL CONSTRAINT [DF_PUBITEMS_PIT_ISTWOUOM] DEFAULT ((0)),
[PIT_ISPLOT] [bit] NULL,
[PIT_SERIALTEMPLATE] [smallint] NULL,
[PIT_ISBOM] [bit] NULL,
[PIT_ISACTIVE] [bit] NULL CONSTRAINT [DF_PUBITEMS_PIT_ISACTIVE] DEFAULT ((1)),
[PIT_ISSERIAL] [bit] NULL,
[UOM_AUTOID] [smallint] NULL,
[ACC_LOCALTUR] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_SOWARRANTY] [decimal] (4, 2) NULL,
[PIT_SOWARTYPE] [smallint] NULL,
[PIT_VATTAXPER] [decimal] (4, 2) NULL,
[PIT_IMPORTTAXPER] [decimal] (5, 2) NULL,
[PIT_EXPORTTAXPER] [decimal] (4, 2) NULL,
[PIT_EXCISETAXPER] [decimal] (4, 2) NULL,
[TR_SOVAT] [smallint] NULL,
[TR_POVAT] [smallint] NULL,
[TR_EXPORTTAX] [smallint] NULL,
[TR_IMPORTTAX] [smallint] NULL,
[TR_POEXCISETAX] [smallint] NULL,
[TR_SOEXCISETAX] [smallint] NULL,
[PIT_PROMANUFOR] [bit] NULL,
[PIT_PROACCURACYPER] [decimal] (4, 2) NULL,
[PIT_PROSCRAPPER] [decimal] (4, 2) NULL,
[PIT_PROESTIMATEDCOST] [decimal] (18, 3) NULL,
[ACC_PROMANUFCOST] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_BARCODE] [varchar] (128) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_SALEPRICETYPE] [smallint] NULL CONSTRAINT [DF_PUBITEMS_PIT_SALEPRICETYPE] DEFAULT ((1)),
[PIT_ROWVERSION] [timestamp] NULL,
[UOM_REFERENCE] [smallint] NULL,
[PIT_ISPUBLIC] [bit] NULL,
[PIT_BRAND] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_STRUCTURE] [varchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_LEADDAYPRODUCTION] [smallint] NULL,
[PIT_BARCODE1] [varchar] (128) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_ISATRIBULTE] [bit] NULL CONSTRAINT [DF_PUBITEMS_PIT_ISATRIBULTE] DEFAULT ((0)),
[PIT_DepreciationTime] [smallint] NULL,
[PIT_UPDATEDATE] [datetime] NULL CONSTRAINT [DF_PUBITEMS_PIT_UPDATEDATE] DEFAULT (getdate()),
[PIT_GrossWeight] [decimal] (18, 5) NULL,
[PIT_NetWeight] [decimal] (18, 5) NULL,
[PIT_Dimension] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBITEMS] ADD CONSTRAINT [PK_PUBITEMS] PRIMARY KEY NONCLUSTERED ([PIT_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_PUBITEMS_1] ON [dbo].[PUBITEMS] ([PIT_ISACTIVE]) INCLUDE ([PIT_AUTOID], [PIT_ITEMNO], [PIT_NAME]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_PUBITEMS_2] ON [dbo].[PUBITEMS] ([PIT_ISACTIVE]) INCLUDE ([PIT_AUTOID], [PIT_UOMID1], [PIT_ITEMNO], [PIT_NAME], [PIT_BARCODE]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_PUBITEMS_ISACTIVE] ON [dbo].[PUBITEMS] ([PIT_ISACTIVE]) INCLUDE ([PIT_AUTOID], [PIT_ITEMNO], [PIT_NAME], [PIT_NAME1], [PIT_NAME2], [PIT_ISPLOT], [PIT_ISSERIAL], [PIT_BARCODE]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [PIT_ITEMNO] ON [dbo].[PUBITEMS] ([PIT_ITEMNO]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [PIT_NAME] ON [dbo].[PUBITEMS] ([PIT_NAME]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [PIT_NAME1] ON [dbo].[PUBITEMS] ([PIT_NAME1]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [PIT_NAME2] ON [dbo].[PUBITEMS] ([PIT_NAME2]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBITEMS] WITH NOCHECK ADD CONSTRAINT [FK_PUBITEMS_PUBUOM] FOREIGN KEY ([PIT_UOMID1]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID]) ON UPDATE CASCADE
GO
EXEC sp_addextendedproperty N'MS_Description', N'thể loại', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIC_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Bom nào', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'BOM_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Quy cach bao bi', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PK_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Kho hàng', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'WH_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Vị trí lưu kho', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ITP_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đơn vị tồn kho 1', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_UOMID1'
GO
EXEC sp_addextendedproperty N'MS_Description', N'đơn vị tồn kho 2', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_UOMID2'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã Item Tự quản lý', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ITEMNO'
GO
EXEC sp_addextendedproperty N'MS_Description', N'tên Item', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_NAME'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thông số kỹ thuật', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_TECHNICALPAR'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Cách tính giá Phần hoạch toán tồn kho
1 Bình quân
2  FIFO
3  LIFO', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_POPRICETYPE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tài khoản kho', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_WAREHOUSE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số lượng tồn kho tối thiểu', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_POSTOCKMINIMUM'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số lượng tồn kho tối Đa', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_POSTOCKMAXIMUM'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Hình thức  
1 Mua
2  Sản xuất', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_POFORM'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Nguồn gốc', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_POMADEIN'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Diễn giải cho mua hàng', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_DESCRIPTION'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Giá Mua', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_POPRICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tài khoản giá thành khi mua', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_POCOSTPRICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tài khoản Tài Sản', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_ASSET'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Có  bảo hành Khong
1 bảo hành
0 không bảo hành
', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ISWARRANTY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tai khoan giam gia khi mua', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_POREDUCE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'GiÁ bán 1', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_SOPRICE1'
GO
EXEC sp_addextendedproperty N'MS_Description', N'GiÁ bán 2', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_SOPRICE2'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tài khoản doanh thu', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_TURNOVER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'bảo hành khi bán', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ISSOWARRANRY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'tài khoản bán trả lại', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_SORETURN'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tài khoản Giảm giá bán', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_SOREDUCE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'ngày tạo', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_CREATEDATE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Image Url', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_IMAGEURL'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% giam gia khi Mua', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_POPERREDUCE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% giam gia khi ban', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_SOPERREDUCE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tài khoản doanh thu nội bộ', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_LOCALTURNOVER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'tài khoản mua hàng trả lại', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_PORETURN'
GO
EXEC sp_addextendedproperty N'MS_Description', N'hàng hóa hay dịch vụ', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ISITEM'
GO
EXEC sp_addextendedproperty N'MS_Description', N'quản lý hai đơn vị tính hay khong', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ISTWOUOM'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Quản lý theo lô hay không', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ISPLOT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Định dạng mẫu để dánh serial', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_SERIALTEMPLATE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'có phải là bom hay không dành cho item', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ISBOM'
GO
EXEC sp_addextendedproperty N'MS_Description', N'kích hoạt', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ISACTIVE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Quản lý theo serial', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ISSERIAL'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đơn vị tính nhập default', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'UOM_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tài khoản doanh thu nội bộ', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_LOCALTUR'
GO
EXEC sp_addextendedproperty N'MS_Description', N'thời gian bảo hành khi bán', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_SOWARRANTY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Loại bảo hành khi bán 
1 ngày 
2 tháng 
3 nam ', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_SOWARTYPE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% VAT', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_VATTAXPER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% thuế nhập khẩu', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_IMPORTTAXPER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% thuế xuất khẩu khi bán', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_EXPORTTAXPER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% thuế tiêu thu đặc biệt', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_EXCISETAXPER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đối tượng thuế đầu ra', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'TR_SOVAT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'đối tượng thuế đầu vào', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'TR_POVAT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đối tượng thuế Xuất khẩu', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'TR_EXPORTTAX'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đối tượng thuế Xuất khẩu', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'TR_IMPORTTAX'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đối tượng thuế tiêu thụ đặc biệt khi mua hàng', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'TR_POEXCISETAX'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đối tượng thuế tiêu thu đặc biệt đầu ra', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'TR_SOEXCISETAX'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mục tiêu sản xuất
1 bán
2 lưu kho', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_PROMANUFOR'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% Độ chính xác', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_PROACCURACYPER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% phế liệu', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_PROSCRAPPER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'ước lượng chi phí', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_PROESTIMATEDCOST'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tài khoản chi phí soản xuất', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'ACC_PROMANUFCOST'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đơn vị tính tham chiếu', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'UOM_REFERENCE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Sản phẩm cộng đồng, phổ biến (Tâm lý)', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_ISPUBLIC'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Nhãn hiệu(Danh mục ảo', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_BRAND'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Cấu trúc (Phân loại A,B)', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_STRUCTURE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số ngày sản xuất', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_LEADDAYPRODUCTION'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thời gian khấu hao tính theo tháng', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_DepreciationTime'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Trọng lượng gồm cả bao bì', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_GrossWeight'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Trọng lượng tĩnh', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_NetWeight'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Kích thước hàng: dài x rộng x cao', 'SCHEMA', N'dbo', 'TABLE', N'PUBITEMS', 'COLUMN', N'PIT_Dimension'
GO

SELECT * FROM dbo.RESCHOICECATEGORY
CREATE TABLE [dbo].[RESCHOICECATEGORY]
(
[RECC_AUTOID] [int] NOT NULL IDENTITY(1, 1),
[RECC_NAME] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RECC_NAME1] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RECC_NAME2] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RECC_NOTE] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RECC_MINCHOICE] [smallint] NOT NULL CONSTRAINT [DF_RESCHOICECATEGORY_RECC_MINCHOICE] DEFAULT ((1)),
[RECC_MAXCHOICE] [smallint] NULL,
[RECC_DISPLAYORDER] [smallint] NULL,
[RECC_ISACTIVE] [bit] NOT NULL CONSTRAINT [DF_RESCHOICECATEGORY_RECC_ISACTIVE] DEFAULT ((1)),
[RECC_ROWVERSION] [timestamp] NOT NULL,
[ItemID] [int] NULL,
[UomID] [int] NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESCHOICECATEGORY] ADD CONSTRAINT [PK_RESCHOICECATEGORY] PRIMARY KEY CLUSTERED ([RECC_AUTOID]) ON [PRIMARY]
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ít nhất', 'SCHEMA', N'dbo', 'TABLE', N'RESCHOICECATEGORY', 'COLUMN', N'RECC_MINCHOICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Nhiều nhất', 'SCHEMA', N'dbo', 'TABLE', N'RESCHOICECATEGORY', 'COLUMN', N'RECC_MAXCHOICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thứ tự trình bày', 'SCHEMA', N'dbo', 'TABLE', N'RESCHOICECATEGORY', 'COLUMN', N'RECC_DISPLAYORDER'
GO

SELECT * FROM dbo.TABLEPRICE
CREATE TABLE [dbo].[TABLEPRICE]
(
[TBP_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[TBP_DOCNO] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[TBP_NAME] [nvarchar] (150) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[TBP_BEGINDATE] [datetime] NULL,
[TBP_ENDDATE] [datetime] NULL,
[OBJ_CREATEBY] [int] NOT NULL,
[ST_AUTOID] [smallint] NOT NULL CONSTRAINT [DF_TABLEPRICE_ST_AUTOID] DEFAULT ((7)),
[TBP_CREATEDATE] [datetime] NULL CONSTRAINT [DF_TABLEPRICE_TBP_CREATEDATE] DEFAULT (getdate()),
[TBP_APPROVEDATE] [datetime] NULL,
[OBJ_APPROVEBY] [int] NULL,
[TBP_UPDATEDATE] [datetime] NULL CONSTRAINT [DF_TABLEPRICE_TBP_UPDATEDATE] DEFAULT (NULL),
[OBJ_UPDATEBY] [int] NULL,
[TBP_STORENAME] [varchar] (500) COLLATE SQL_Latin1_General_CP1_CI_AS NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[TABLEPRICE] ADD CONSTRAINT [PK_TABLEPRICE] PRIMARY KEY CLUSTERED ([TBP_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[TABLEPRICE] WITH NOCHECK ADD CONSTRAINT [FK_TABLEPRICE_CreateBy] FOREIGN KEY ([OBJ_CREATEBY]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[TABLEPRICE] WITH NOCHECK ADD CONSTRAINT [FK_TABLEPRICE_PUBSTATUS] FOREIGN KEY ([ST_AUTOID]) REFERENCES [dbo].[PUBSTATUS] ([ST_AUTOID])
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã tự động tăng', 'SCHEMA', N'dbo', 'TABLE', N'TABLEPRICE', 'COLUMN', N'TBP_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã quản lý không chùng', 'SCHEMA', N'dbo', 'TABLE', N'TABLEPRICE', 'COLUMN', N'TBP_DOCNO'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tên bảng giá', 'SCHEMA', N'dbo', 'TABLE', N'TABLEPRICE', 'COLUMN', N'TBP_NAME'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ngày bắt đầu ', 'SCHEMA', N'dbo', 'TABLE', N'TABLEPRICE', 'COLUMN', N'TBP_BEGINDATE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ngày kế thúc', 'SCHEMA', N'dbo', 'TABLE', N'TABLEPRICE', 'COLUMN', N'TBP_ENDDATE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Trạng thái', 'SCHEMA', N'dbo', 'TABLE', N'TABLEPRICE', 'COLUMN', N'ST_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ngày tạo', 'SCHEMA', N'dbo', 'TABLE', N'TABLEPRICE', 'COLUMN', N'TBP_CREATEDATE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ngày duyệt', 'SCHEMA', N'dbo', 'TABLE', N'TABLEPRICE', 'COLUMN', N'TBP_APPROVEDATE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Người duyệt', 'SCHEMA', N'dbo', 'TABLE', N'TABLEPRICE', 'COLUMN', N'OBJ_APPROVEBY'
GO


CREATE TABLE [dbo].[PUBSALEPRICE]
(
[SP_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[ICSJ_AUTOID] [bigint] NULL,
[SP_WHBEGINDATE] [date] NULL,
[SP_WHENDDATE] [date] NULL,
[SP_ISVATINCLUDE] [bit] NOT NULL CONSTRAINT [DF_PUBSALEPRICE_SP_ISVATINCLUDE] DEFAULT ((0)),
[PIT_AUTOID] [int] NULL,
[UOM_AUTOID] [smallint] NULL,
[CUR_AUTOID] [smallint] NULL,
[TBP_AUTOID] [bigint] NULL,
[SP_PRIORITY] [smallint] NULL,
[ATD_AUTOID] [bigint] NULL,
[SP_STRATTRIBUTE] [nvarchar] (500) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[COST_PRICE] [decimal] (18, 5) NULL,
[PURCHASE_PRICE] [decimal] (18, 5) NULL,
[MARGIN] [decimal] (5, 2) NULL,
[SP_UPDATEDATE] [datetime] NULL CONSTRAINT [DF_PUBSALEPRICE_SP_UpdateDate] DEFAULT (getdate()),
[SP_ISSVC] [bit] NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBSALEPRICE] ADD CONSTRAINT [PK_PUBSALEPRICE] PRIMARY KEY CLUSTERED ([SP_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_PUBSALEPRICE_PIT_TBP] ON [dbo].[PUBSALEPRICE] ([PIT_AUTOID], [TBP_AUTOID]) INCLUDE ([SP_AUTOID], [UOM_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_PUBSALEPRICE1] ON [dbo].[PUBSALEPRICE] ([TBP_AUTOID]) INCLUDE ([PIT_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_PUBSALEPRICE2] ON [dbo].[PUBSALEPRICE] ([TBP_AUTOID]) INCLUDE ([SP_AUTOID], [PIT_AUTOID], [UOM_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBSALEPRICE] WITH NOCHECK ADD CONSTRAINT [FK_PUBSALEPRICE_ATDIMENTIONS] FOREIGN KEY ([ATD_AUTOID]) REFERENCES [dbo].[ATDIMENTIONS] ([ATD_AUTOID])
GO
ALTER TABLE [dbo].[PUBSALEPRICE] WITH NOCHECK ADD CONSTRAINT [FK_PUBSALEPRICE_ICSTOCKJOIN] FOREIGN KEY ([ICSJ_AUTOID]) REFERENCES [dbo].[ICSTOCKJOIN] ([ICSJ_AUTOID])
GO
ALTER TABLE [dbo].[PUBSALEPRICE] WITH NOCHECK ADD CONSTRAINT [FK_PUBSALEPRICE_PUBCURRENCY] FOREIGN KEY ([CUR_AUTOID]) REFERENCES [dbo].[PUBCURRENCY] ([CUR_AUTOID])
GO
ALTER TABLE [dbo].[PUBSALEPRICE] WITH NOCHECK ADD CONSTRAINT [FK_PUBSALEPRICE_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[PUBSALEPRICE] WITH NOCHECK ADD CONSTRAINT [FK_PUBSALEPRICE_PUBUOM] FOREIGN KEY ([UOM_AUTOID]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[PUBSALEPRICE] WITH NOCHECK ADD CONSTRAINT [FK_PUBSALEPRICE_TABLEPRICE] FOREIGN KEY ([TBP_AUTOID]) REFERENCES [dbo].[TABLEPRICE] ([TBP_AUTOID]) ON UPDATE CASCADE
GO
EXEC sp_addextendedproperty N'MS_Description', N'Dimention thuộc tính', 'SCHEMA', N'dbo', 'TABLE', N'PUBSALEPRICE', 'COLUMN', N'ATD_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Giá vốn = giá mua + chi phí (Tại thời điểm tạo giá)', 'SCHEMA', N'dbo', 'TABLE', N'PUBSALEPRICE', 'COLUMN', N'COST_PRICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Giá mua của mặt hàng tại thời điểm làm giá', 'SCHEMA', N'dbo', 'TABLE', N'PUBSALEPRICE', 'COLUMN', N'PURCHASE_PRICE'
GO

SELECT * FROM dbo.PUBSALEPRICEDETAIL
CREATE TABLE [dbo].[PUBSALEPRICEDETAIL]
(
[SP_AUTOID] [bigint] NOT NULL,
[clPrice] [decimal] (18, 5) NULL,
[clPrice1] [decimal] (18, 5) NULL,
[clPrice2] [decimal] (18, 5) NULL,
[clPrice3] [decimal] (18, 5) NULL,
[clPrice4] [decimal] (18, 5) NULL,
[clPrice5] [decimal] (18, 5) NULL,
[clPrice6] [decimal] (18, 5) NULL,
[clPrice7] [decimal] (18, 5) NULL,
[clPrice8] [decimal] (18, 5) NULL,
[clPrice9] [decimal] (18, 5) NULL,
[clPrice10] [decimal] (18, 5) NULL,
[clPrice11] [decimal] (18, 5) NULL,
[clPrice12] [decimal] (18, 5) NULL,
[clPrice13] [decimal] (18, 5) NULL,
[clPrice14] [decimal] (18, 5) NULL,
[clPrice15] [decimal] (18, 0) NULL,
[clPrice16] [decimal] (18, 5) NULL,
[clPrice17] [decimal] (18, 5) NULL,
[clPrice18] [decimal] (18, 5) NULL,
[clPrice19] [decimal] (18, 5) NULL,
[clPrice20] [decimal] (18, 5) NULL,
[clPrice21] [decimal] (18, 5) NULL,
[clPrice22] [decimal] (18, 5) NULL,
[clPrice23] [decimal] (18, 5) NULL,
[clPrice24] [decimal] (18, 5) NULL,
[clPrice25] [decimal] (18, 5) NULL,
[clPrice26] [decimal] (18, 5) NULL,
[clPrice27] [decimal] (18, 5) NULL,
[clPrice28] [decimal] (18, 5) NULL,
[clPrice29] [decimal] (18, 5) NULL,
[clPrice30] [decimal] (18, 5) NULL,
[clPrice31] [decimal] (18, 5) NULL,
[clPrice32] [decimal] (18, 5) NULL,
[clPrice33] [decimal] (18, 5) NULL,
[clPrice34] [decimal] (18, 5) NULL,
[clPrice35] [decimal] (18, 5) NULL,
[clPrice36] [decimal] (18, 5) NULL,
[clPrice37] [decimal] (18, 5) NULL,
[clPrice38] [decimal] (18, 5) NULL,
[clPrice39] [decimal] (18, 5) NULL,
[clPrice40] [decimal] (18, 5) NULL,
[clPrice41] [decimal] (18, 5) NULL,
[clPrice42] [decimal] (18, 5) NULL,
[clPrice43] [decimal] (18, 5) NULL,
[clPrice44] [decimal] (18, 5) NULL,
[clPrice45] [decimal] (18, 5) NULL,
[clPrice46] [decimal] (18, 5) NULL,
[clPrice47] [decimal] (18, 5) NULL,
[clPrice48] [decimal] (18, 5) NULL,
[clPrice49] [decimal] (18, 5) NULL,
[clPrice50] [decimal] (18, 5) NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBSALEPRICEDETAIL] ADD CONSTRAINT [PK_PUBSALEPRICEDETAIL] PRIMARY KEY CLUSTERED ([SP_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBSALEPRICEDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_PUBSALEPRICEDETAIL_PUBSALEPRICE] FOREIGN KEY ([SP_AUTOID]) REFERENCES [dbo].[PUBSALEPRICE] ([SP_AUTOID]) ON UPDATE CASCADE
GO

SELECT * FROM dbo.RESSHIFTCREATE TABLE [dbo].[RESSHIFT]
(
[RSH_AUTOID] [int] NOT NULL IDENTITY(1, 1),
[RSH_CODE] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RSH_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RSH_NAME1] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RSH_NAME2] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RSH_BEGINTIME] [time] (0) NOT NULL,
[RSH_ENDTIME] [time] (0) NOT NULL,
[RSH_ISNEXTDAY] [bit] NOT NULL CONSTRAINT [DF_RESSHIFT_RSH_ISNEXTDAY] DEFAULT ((0)),
[RSH_NOTE] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RSH_ROWVERSION] [timestamp] NOT NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSHIFT] ADD CONSTRAINT [PK_RESSHIFT] PRIMARY KEY CLUSTERED ([RSH_AUTOID]) ON [PRIMARY]
GO


SELECT * FROM RESSHIFT
CREATE TABLE [dbo].[RESSHIFTCOUNTER]
(
[RSC_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[RSH_AUTOID] [int] NULL,
[RECT_AUTOID] [int] NULL,
[RSC_DATETIMEIN] [datetime] NULL,
[RSC_DATETIMEOUT] [datetime] NULL,
[OBJ_FROM] [int] NULL,
[OBJ_FROM_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_TO] [int] NULL,
[OBJ_TO_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[CUR_AUTOID] [smallint] NULL,
[RSC_RATE] [decimal] (18, 5) NULL CONSTRAINT [DF_RESSHIFTCOUNTER_RSC_RATE] DEFAULT ((1)),
[RSC_FIRSTCASH] [decimal] (18, 5) NULL CONSTRAINT [DF_RESSHIFTCOUNTER_RES_FIRSTCASHSHIFT] DEFAULT ((0)),
[RSC_FIRSTCASHEXCHANGE] [decimal] (18, 5) NULL CONSTRAINT [DF_RESSHIFTCOUNTER_RSC_FIRSTCASHEXCHANGE] DEFAULT ((0)),
[RSC_HOLDCASH] [decimal] (18, 5) NULL CONSTRAINT [DF_RESSHIFTCOUNTER_RSC_HOLDCASHCOUNTER] DEFAULT ((0)),
[RSC_HOLDCASHEXCHANGE] [decimal] (18, 5) NULL CONSTRAINT [DF_RESSHIFTCOUNTER_RSC_HOLDCASHEXCHANGE] DEFAULT ((0)),
[ORG_AUTOID] [int] NULL,
[RSC_NOTE] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RSC_ROWVERSION] [timestamp] NOT NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSHIFTCOUNTER] ADD CONSTRAINT [PK_RESSHIFTCOUNTER_1] PRIMARY KEY CLUSTERED ([RSC_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSHIFTCOUNTER] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTCOUNTER_PUBCURRENCY] FOREIGN KEY ([CUR_AUTOID]) REFERENCES [dbo].[PUBCURRENCY] ([CUR_AUTOID])
GO
ALTER TABLE [dbo].[RESSHIFTCOUNTER] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTCOUNTER_PUBOBJECT] FOREIGN KEY ([OBJ_FROM]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESSHIFTCOUNTER] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTCOUNTER_PUBOBJECT1] FOREIGN KEY ([OBJ_TO]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[RESSHIFTCOUNTER] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTCOUNTER_PUBOBJECT2] FOREIGN KEY ([ORG_AUTOID]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[RESSHIFTCOUNTER] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTCOUNTER_RESCOUNTER] FOREIGN KEY ([RECT_AUTOID]) REFERENCES [dbo].[RESCOUNTER] ([RECT_AUTOID])
GO
EXEC sp_addextendedproperty N'MS_Description', N'MÃ CA', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'RSH_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'QUẦY', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'RECT_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'NGÀY GIỜ VÀO', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'RSC_DATETIMEIN'
GO
EXEC sp_addextendedproperty N'MS_Description', N'NGÀY GIỜ RA', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'RSC_DATETIMEOUT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'NHÂN VIÊN VÀO', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'OBJ_FROM'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TÊN NV', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'OBJ_FROM_NAME'
GO
EXEC sp_addextendedproperty N'MS_Description', N'NHÂN VIÊN RA', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'OBJ_TO'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TỶ GIÁ', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'RSC_RATE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TIỀN ĐẦU CA NGUYÊN TỆ', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'RSC_FIRSTCASH'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TIỀN ĐẦU CA QUY ĐỔI', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'RSC_FIRSTCASHEXCHANGE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TIỀN GIỮ LẠI QUẦY NGUYÊN TỆ', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'RSC_HOLDCASH'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TIỀN GIỮ LẠI QUẦY', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'RSC_HOLDCASHEXCHANGE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'MÃ TRUNG TÂM', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER', 'COLUMN', N'ORG_AUTOID'
GO


SELECT * FROM dbo.RESSHIFTCOUNTER_DETAIL
CREATE TABLE [dbo].[RESSHIFTCOUNTER_DETAIL]
(
[RSCD_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[RSC_AUTOID] [bigint] NOT NULL,
[RUC_AUTOID] [bigint] NULL,
[RSCD_VALUE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESSHIFTCOUNTER_DETAIL_RSCD_VALUE] DEFAULT ((0)),
[RSCD_ROWVERSION] [timestamp] NOT NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSHIFTCOUNTER_DETAIL] ADD CONSTRAINT [PK_RESSHIFTCOUNTER_DETAIL] PRIMARY KEY CLUSTERED ([RSCD_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSHIFTCOUNTER_DETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTCOUNTER_DETAIL_RESSHIFTCOUNTER] FOREIGN KEY ([RSC_AUTOID]) REFERENCES [dbo].[RESSHIFTCOUNTER] ([RSC_AUTOID])
GO
ALTER TABLE [dbo].[RESSHIFTCOUNTER_DETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTCOUNTER_DETAIL_RESUNITCURRENCY] FOREIGN KEY ([RUC_AUTOID]) REFERENCES [dbo].[RESUNITCURRENCY] ([RUC_AUTOID])
GO
EXEC sp_addextendedproperty N'MS_Description', N'NẾU NULL LÀ LOẠI TIỀN KHÁC', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER_DETAIL', 'COLUMN', N'RUC_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'GIÁ TRỊ TIỀN', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTCOUNTER_DETAIL', 'COLUMN', N'RSCD_VALUE'
GO

SELECT * FROM dbo.RESSHIFTSALE
CREATE TABLE [dbo].[RESSHIFTSALE]
(
[RSA_AUTOID] [bigint] NOT NULL,
[RSH_AUTOID] [int] NOT NULL,
[WH_AUTOID] [int] NOT NULL,
[RSA_DATETIME] [datetime] NOT NULL,
[OBJ_FROM] [int] NOT NULL,
[OBJ_FROM_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_TO] [int] NOT NULL,
[OBJ_TO_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[ORG_AUTOID] [int] NOT NULL,
[RSA_NOTE] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSHIFTSALE] ADD CONSTRAINT [PK_RESSHIFTSALE] PRIMARY KEY CLUSTERED ([RSA_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSHIFTSALE] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTSALE_PUBWAREHOUSE] FOREIGN KEY ([WH_AUTOID]) REFERENCES [dbo].[PUBWAREHOUSE] ([WH_AUTOID])
GO
EXEC sp_addextendedproperty N'MS_Description', N'MÃ CA', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTSALE', 'COLUMN', N'RSH_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'MÃ QUẦY BÁN HÀNG (TỪ BẢNG KHO)', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTSALE', 'COLUMN', N'WH_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'THỜI GIAN GIAO', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTSALE', 'COLUMN', N'RSA_DATETIME'
GO


SELECT * FROM dbo.RESSHIFTSALE_DETAIL
CREATE TABLE [dbo].[RESSHIFTSALE_DETAIL]
(
[RSAT_AUTOID] [bigint] NOT NULL,
[RSA_AUTOID] [bigint] NOT NULL,
[PIT_AUTOID] [int] NOT NULL,
[PIT_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RSAT_ONHANDQTY] [decimal] (18, 5) NOT NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSHIFTSALE_DETAIL] ADD CONSTRAINT [PK_RESSHIFTSALE_DETAIL] PRIMARY KEY CLUSTERED ([RSAT_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSHIFTSALE_DETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTSALE_DETAIL_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESSHIFTSALE_DETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESSHIFTSALE_DETAIL_RESSHIFTSALE] FOREIGN KEY ([RSA_AUTOID]) REFERENCES [dbo].[RESSHIFTSALE] ([RSA_AUTOID])
GO
EXEC sp_addextendedproperty N'MS_Description', N'SỐ LƯỢNG CÒN TRÊN QUẦY', 'SCHEMA', N'dbo', 'TABLE', N'RESSHIFTSALE_DETAIL', 'COLUMN', N'RSAT_ONHANDQTY'
GO

SELECT * FROM dbo.RESKITCHEN
CREATE TABLE [dbo].[RESKITCHEN]
(
[REK_AUTOID] [int] NOT NULL IDENTITY(1, 1),
[REK_DEFINEID] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[REK_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[REK_NAME1] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REK_NAME2] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[ORG_AUTOID] [int] NULL,
[RER_REPORTKEY] [int] NULL,
[REK_PRINTERNAME] [varchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REK_PRINTCOPY] [int] NOT NULL CONSTRAINT [DF_RESKITCHEN_REK_PRINTCOPY] DEFAULT ((1)),
[REK_PRINTNUMBER] [int] NOT NULL CONSTRAINT [DF_RESKITCHEN_REK_PRINTNUMBER] DEFAULT ((1)),
[REK_DATEPRINT] [datetime2] (7) NULL CONSTRAINT [DF_RESKITCHEN_REK_DATEPRINT] DEFAULT (getdate()),
[REK_ISACTIVE] [bit] NOT NULL CONSTRAINT [DF_RESKITCHEN_REK_ISACTIVE] DEFAULT ((1)),
[REK_ROWVERSION] [timestamp] NOT NULL,
[REK_PRINTIP] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESKITCHEN] ADD CONSTRAINT [PK_RESKITCHEN] PRIMARY KEY CLUSTERED ([REK_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESKITCHEN] WITH NOCHECK ADD CONSTRAINT [FK_RESKITCHEN_PUBOBJECT] FOREIGN KEY ([ORG_AUTOID]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID]) ON UPDATE CASCADE
GO
EXEC sp_addextendedproperty N'MS_Description', N'Key report', 'SCHEMA', N'dbo', 'TABLE', N'RESKITCHEN', 'COLUMN', N'RER_REPORTKEY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tên máy in', 'SCHEMA', N'dbo', 'TABLE', N'RESKITCHEN', 'COLUMN', N'REK_PRINTERNAME'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số bản sao', 'SCHEMA', N'dbo', 'TABLE', N'RESKITCHEN', 'COLUMN', N'REK_PRINTCOPY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số thứ tự bản bản in trong ngày', 'SCHEMA', N'dbo', 'TABLE', N'RESKITCHEN', 'COLUMN', N'REK_PRINTNUMBER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ngày in', 'SCHEMA', N'dbo', 'TABLE', N'RESKITCHEN', 'COLUMN', N'REK_DATEPRINT'
GO

SELECT * FROM dbo.RESTICKETCREATE TABLE [dbo].[RESTICKET]
(
[RETK_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[RETK_CODE] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RETK_TIMEIN] [datetime] NOT NULL,
[RETK_TIMEOUT] [datetime] NULL,
[OBJ_CUSTOMER] [int] NULL,
[OBJ_CUSTOMERNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RETK_CUSTOMERQUANTITY] [int] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_CUSTOMERQUANTITY] DEFAULT ((1)),
[CUR_AUTOID] [smallint] NOT NULL,
[RETK_EXCHANGERATE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_EXCHANGERATE] DEFAULT ((1)),
[RETK_MONEYSUM] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_MONEYSUM] DEFAULT ((0)),
[RETK_DISCOUNTPERCENT] [float] NULL CONSTRAINT [DF_RESTICKET_RETK_DISCOUNTPERCENT] DEFAULT ((0)),
[RETK_DISCOUNTDETAIL] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_DISCOUNTDETAIL] DEFAULT ((0)),
[RETK_DISCOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_DISCOUNT] DEFAULT ((0)),
[RETK_DISCOUNTREASON] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RETK_DISCOUNTSUM] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_DISCOUNTSUM] DEFAULT ((0)),
[RETK_ISCASH] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISCASH] DEFAULT ((0)),
[RETK_ISCASHDRAFT] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISCASHDRAFT] DEFAULT ((0)),
[RETK_MONEYPAID] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_MONEYPAID] DEFAULT ((0)),
[RETK_DEPOSITS] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_DEPOSITS] DEFAULT ((0)),
[RETK_MONEYHOUR] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_MONEYHOUR] DEFAULT ((0)),
[RETK_MONEYSERVICES] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_MONEYSERVICES] DEFAULT ((0)),
[OBJ_EMPLOYEECREATE] [int] NOT NULL,
[OBJ_EMPLOYEENAMECREATE] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RETK_TIMECREATE] [datetime] NOT NULL,
[OBJ_EMPLOYEECASH] [int] NULL,
[OBJ_EMPLOYEECASHNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RETK_TIMECLOSETICKET] [datetime] NULL,
[RETK_TIMEEDITTICKET] [datetime] NULL,
[RETK_NUMBEROFPRINT] [int] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_NUMBEROFPRINT] DEFAULT ((0)),
[RETK_TRANFERTABLE] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_TRANFERTABLE] DEFAULT ((0)),
[RETK_SPLITTABLE] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_SPLITTABLE] DEFAULT ((0)),
[OBJ_WAITER] [int] NULL,
[OBJ_WAITERNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RETK_SERVICEPER] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_SERVICEPER] DEFAULT ((0)),
[RETK_MONEYSERVICECHARGE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_MONEYSERVICECHARGE] DEFAULT ((0)),
[RETK_VATPER] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_VATPER] DEFAULT ((0)),
[RETK_MONEYVAT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_MONEYVAT] DEFAULT ((0)),
[RIE_AUTOID] [int] NULL,
[RETK_ISCANCEL] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISCANCEL] DEFAULT ((0)),
[RETK_BARCODE] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RETK_ISTRANFER] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISTRANFER] DEFAULT ((0)),
[REA_AUTOID] [int] NULL,
[RETK_PCNAME] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RESS_AUTOID] [smallint] NULL,
[RETK_ISHIDE] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISHIDE] DEFAULT ((0)),
[RETK_MONEYREFUND] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_MONEYREFUND] DEFAULT ((0)),
[RETK_PAYMENTAMOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_PAYMENTAMOUNT] DEFAULT ((0)),
[RETK_MONEYTIP] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_MONEYTIP] DEFAULT ((0)),
[OBJ_MANAGER] [int] NULL,
[OBJ_MANAGERNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RETK_NOTE] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RPC_AUTOID] [bigint] NULL,
[RPC_DEFINEID] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REDT_AUTOID] [int] NULL,
[RETK_EXCISEPER] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_EXCISEPER] DEFAULT ((0)),
[RETK_EXCISE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_EXCISE] DEFAULT ((0)),
[RETK_TOTALEXCISE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_TOTALEXCISE] DEFAULT ((0)),
[RETK_ISGUEST] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISGUEST] DEFAULT ((0)),
[RETK_FOREIGNGUESTQTY] [smallint] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_FOREIGNGUESTQTY] DEFAULT ((0)),
[RETK_CHILDRENQTY] [smallint] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_CHILDRENQTY] DEFAULT ((0)),
[RETK_MALEQTY] [smallint] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_MALEQTY] DEFAULT ((0)),
[RETK_ISHOLD] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISHOLD] DEFAULT ((0)),
[POG_AUTOID] [int] NULL,
[RETK_ROUND] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ROUND] DEFAULT ((0)),
[RSH_AUTOID] [int] NULL,
[RETK_ISRETAIL] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISRETAIL] DEFAULT ((0)),
[RETK_ISINVOICE] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISINVOICE] DEFAULT ((0)),
[RETK_ISROSE] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISROSE] DEFAULT ((0)),
[RETK_ROWVERSION] [timestamp] NOT NULL,
[RSP_POSID] [int] NOT NULL,
[RECT_AUTOID] [int] NULL,
[RETK_VATPERSERVICE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKET_RETK_VATPERSERVICE] DEFAULT ((0)),
[RETK_VIPDISCOUNTTYPE] [int] NULL,
[RETK_ISRECALL] [bit] NOT NULL CONSTRAINT [DF_RESTICKET_RETK_ISRECALL] DEFAULT ((0))
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESTICKET] ADD CONSTRAINT [PK_RESTICKET] PRIMARY KEY NONCLUSTERED ([RETK_AUTOID]) ON [PRIMARY]
GO
CREATE UNIQUE NONCLUSTERED INDEX [RETK_CODE] ON [dbo].[RESTICKET] ([RETK_CODE]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET5] ON [dbo].[RESTICKET] ([OBJ_CUSTOMER], [RETK_ISCANCEL], [RETK_TIMEIN]) INCLUDE ([RETK_AUTOID], [RETK_CODE], [RETK_BARCODE]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET6] ON [dbo].[RESTICKET] ([RETK_CODE], [RETK_ISCANCEL]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET] ON [dbo].[RESTICKET] ([RETK_ISCASH], [RETK_ISCANCEL], [RETK_ISGUEST], [RETK_ISRETAIL]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET3] ON [dbo].[RESTICKET] ([RETK_ISCASH], [RETK_ISCANCEL]) INCLUDE ([RETK_CODE], [OBJ_CUSTOMER], [RETK_DISCOUNTSUM], [RETK_TIMECLOSETICKET], [RETK_PAYMENTAMOUNT], [RPC_AUTOID], [RPC_DEFINEID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET2] ON [dbo].[RESTICKET] ([RETK_ISCASH], [RETK_ISCANCEL], [RETK_ISRETAIL]) INCLUDE ([RETK_AUTOID], [RETK_CODE], [RETK_TIMEIN], [RETK_CUSTOMERQUANTITY], [REA_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET_ISCASHANDCANCEL] ON [dbo].[RESTICKET] ([RETK_ISCASH], [RETK_ISCANCEL], [RETK_PAYMENTAMOUNT]) INCLUDE ([RETK_AUTOID], [RETK_CODE], [OBJ_CUSTOMER], [RETK_TIMECLOSETICKET], [RPC_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET1] ON [dbo].[RESTICKET] ([RETK_ISCASH], [RETK_ISCANCEL], [RETK_TIMECLOSETICKET]) INCLUDE ([RETK_AUTOID], [RETK_CODE], [RECT_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET_ISCASH] ON [dbo].[RESTICKET] ([RETK_ISCASH]) INCLUDE ([RETK_AUTOID], [CUR_AUTOID], [RETK_TIMECREATE], [RETK_TIMECLOSETICKET], [RETK_ISCANCEL], [REA_AUTOID], [RETK_ISGUEST], [RETK_ISROSE], [RECT_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [RETK_TIMECREATE] ON [dbo].[RESTICKET] ([RETK_TIMECREATE]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [RETK_TIMECLOSETICKET] ON [dbo].[RESTICKET] ([RETK_TIMECLOSETICKET], [RETK_TIMEIN], [RETK_TIMEOUT]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET4] ON [dbo].[RESTICKET] ([RPC_AUTOID]) INCLUDE ([RETK_AUTOID], [RPC_DEFINEID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKET7] ON [dbo].[RESTICKET] ([RETK_ISCASH], [RETK_ISCANCEL], [RETK_ISRETAIL]) INCLUDE ([RETK_AUTOID], [RETK_CODE], [RETK_TIMEIN], [RETK_PAYMENTAMOUNT], [OBJ_EMPLOYEECREATE], [RETK_NUMBEROFPRINT], [OBJ_CUSTOMERNAME], [RPC_AUTOID], [RETK_CUSTOMERQUANTITY], [RETK_FOREIGNGUESTQTY], [RETK_CHILDRENQTY], [RETK_MALEQTY], [RETK_NOTE]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESTICKET] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKET_PUBCURRENCY] FOREIGN KEY ([CUR_AUTOID]) REFERENCES [dbo].[PUBCURRENCY] ([CUR_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKET] ADD CONSTRAINT [FK_RESTICKET_PUBOBJECT] FOREIGN KEY ([OBJ_CUSTOMER]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKET] ADD CONSTRAINT [FK_RESTICKET_PUBOBJECT1] FOREIGN KEY ([OBJ_EMPLOYEECREATE]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKET] ADD CONSTRAINT [FK_RESTICKET_PUBOBJECT2] FOREIGN KEY ([OBJ_EMPLOYEECASH]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKET] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKET_PUBOBJGROUP] FOREIGN KEY ([POG_AUTOID]) REFERENCES [dbo].[PUBOBJGROUP] ([POG_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKET] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKET_RESAREA] FOREIGN KEY ([REA_AUTOID]) REFERENCES [dbo].[RESAREA] ([REA_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKET] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKET_RESCOUNTER] FOREIGN KEY ([RECT_AUTOID]) REFERENCES [dbo].[RESCOUNTER] ([RECT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKET] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKET_RESDISCOUNTTYPE] FOREIGN KEY ([REDT_AUTOID]) REFERENCES [dbo].[RESDISCOUNTTYPE] ([REDT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKET] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKET_RESPOS] FOREIGN KEY ([RSP_POSID]) REFERENCES [dbo].[RESPOS] ([RSP_POSID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKET] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKET_RESPROMOCARD] FOREIGN KEY ([RPC_AUTOID]) REFERENCES [dbo].[RESPROMOCARD] ([RPC_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKET] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKET_RESSHIFT] FOREIGN KEY ([RSH_AUTOID]) REFERENCES [dbo].[RESSHIFT] ([RSH_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKET] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKET_RESTIMETYPE] FOREIGN KEY ([RIE_AUTOID]) REFERENCES [dbo].[RESTIMETYPE] ([RIE_AUTOID]) ON UPDATE CASCADE
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã phiếu : Số Order-Ngay- LHKDoang- IDTrungTam', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_CODE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tổng khách nam + nữ + trẻ em', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_CUSTOMERQUANTITY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'MoneyService + VAT + DVu + bo', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_MONEYSUM'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tổng giảm giá trên mặt hàng (mới thêm)', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_DISCOUNTDETAIL'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TIỀN GIẢM GIÁ CỦA PHIẾU', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_DISCOUNT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'LÝ DO GIẢM GIÁ TRÊN PHIẾU', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_DISCOUNTREASON'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tổng giảm giá trên phiếu + từng mặt hàng', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_DISCOUNTSUM'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tiền đã trả', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_MONEYPAID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tiền hàng', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_MONEYSERVICES'
GO
EXEC sp_addextendedproperty N'MS_Description', N'%Phí dịch vụ', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_SERVICEPER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Phí dịch vụ', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_MONEYSERVICECHARGE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'= (RETK_MONEYSERVICE - RETK_DISCOUNTSUM) * RETK_VATPER', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_MONEYVAT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Chuyển khoản', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_ISTRANFER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Khu', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'REA_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ca làm việc', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RESS_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TIỀN TRẢ LẠI', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_MONEYREFUND'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Phải thanh toán = MoneySum - giảm giá - tiền cọc', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_PAYMENTAMOUNT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TIỀN BOA', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_MONEYTIP'
GO
EXEC sp_addextendedproperty N'MS_Description', N'NHÂN VIÊN QUẢN LÝ', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'OBJ_MANAGERNAME'
GO
EXEC sp_addextendedproperty N'MS_Description', N'GHI CHÚ', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_NOTE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'ID THẺ KM', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RPC_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'MÃ THẺ KM', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RPC_DEFINEID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã chính sách giảm giá tự động, chọn, hoặc Coupon', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'REDT_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% TIÊU THỤ ĐẶC BIỆT', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_EXCISEPER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TIỀN THUẾ TTĐB', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_EXCISE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TỔNG TTDB (PHIEU + ITEM)', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_TOTALEXCISE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TIẾP KHÁCH?', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_ISGUEST'
GO
EXEC sp_addextendedproperty N'MS_Description', N'SL KHÁCH NN', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_FOREIGNGUESTQTY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'SL TRẺ EM', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_CHILDRENQTY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'SL KHÁCH NAM', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_MALEQTY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'ĐANG HOLD', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_ISHOLD'
GO
EXEC sp_addextendedproperty N'MS_Description', N'NHÓM KHÁCH', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'POG_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'KHOẢNG CÁCH LÀM TRÒN', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_ROUND'
GO
EXEC sp_addextendedproperty N'MS_Description', N'ID CA LÀM VIỆC', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RSH_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'PHIẾU BÁN LẺ', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_ISRETAIL'
GO
EXEC sp_addextendedproperty N'MS_Description', N'HÓA ĐƠN ĐỎ?', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_ISINVOICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Dùng cho phiếu trả lại', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_ISROSE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'% VAT PHI PHUC VU', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_VATPERSERVICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Chính sách giảm giá của thẻ VIP', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_VIPDISCOUNTTYPE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Có gọi lại phiếu', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKET', 'COLUMN', N'RETK_ISRECALL'
GO

SELECT * FROM RESORDER
CREATE TABLE [dbo].[RESORDER]
(
[REO_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[REO_ORDERNO] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[OBJ_ORDER] [int] NOT NULL,
[OBJ_ORDERNAME] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RETK_AUTOID] [bigint] NOT NULL,
[REO_TIME] [datetime] NOT NULL CONSTRAINT [DF_RESORDER_REO_TIME] DEFAULT (getdate()),
[REO_STATUS] [tinyint] NOT NULL CONSTRAINT [DF_RESORDER_REO_STATUS] DEFAULT ((0)),
[REO_ROWVERSION] [timestamp] NOT NULL,
[REO_NOTE] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REO_SENDTIME] [datetime] NULL,
[SourceOrder] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESORDER] ADD CONSTRAINT [PK_RESORDER] PRIMARY KEY CLUSTERED ([REO_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESORDER1] ON [dbo].[RESORDER] ([REO_STATUS]) INCLUDE ([RETK_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESORDER_STATUS] ON [dbo].[RESORDER] ([RETK_AUTOID], [REO_STATUS]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESORDER2] ON [dbo].[RESORDER] ([REO_STATUS]) INCLUDE ([REO_ORDERNO], [RETK_AUTOID], [REO_SENDTIME]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESORDER] WITH NOCHECK ADD CONSTRAINT [FK_RESORDER_PUBOBJECT] FOREIGN KEY ([OBJ_ORDER]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESORDER] WITH NOCHECK ADD CONSTRAINT [FK_RESORDER_RESTICKET] FOREIGN KEY ([RETK_AUTOID]) REFERENCES [dbo].[RESTICKET] ([RETK_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESORDER] NOCHECK CONSTRAINT [FK_RESORDER_RESTICKET]
GO
EXEC sp_addextendedproperty N'MS_Description', N'SỐ ORDER', 'SCHEMA', N'dbo', 'TABLE', N'RESORDER', 'COLUMN', N'REO_ORDERNO'
GO
EXEC sp_addextendedproperty N'MS_Description', N'ID NV ORDER', 'SCHEMA', N'dbo', 'TABLE', N'RESORDER', 'COLUMN', N'OBJ_ORDER'
GO
EXEC sp_addextendedproperty N'MS_Description', N'TÊN NV ORDER', 'SCHEMA', N'dbo', 'TABLE', N'RESORDER', 'COLUMN', N'OBJ_ORDERNAME'
GO
EXEC sp_addextendedproperty N'MS_Description', N'ID PHIẾU', 'SCHEMA', N'dbo', 'TABLE', N'RESORDER', 'COLUMN', N'RETK_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'THỜI GIAN ORDER', 'SCHEMA', N'dbo', 'TABLE', N'RESORDER', 'COLUMN', N'REO_TIME'
GO
EXEC sp_addextendedproperty N'MS_Description', N'0 : CHƯA, 1: ĐÃ GỬI, 2: HUỶ', 'SCHEMA', N'dbo', 'TABLE', N'RESORDER', 'COLUMN', N'REO_STATUS'
GO


SELECT * FROM dbo.RESORDERDETAIL
CREATE TABLE [dbo].[RESORDERDETAIL]
(
[REOD_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[REO_AUTOID] [bigint] NOT NULL,
[PIT_AUTOID] [int] NULL,
[PIT_ITEMNO] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REOD_UOM] [smallint] NOT NULL,
[REOD_QUANTITY] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_QUANTITY] DEFAULT ((1)),
[RIS_AUTOID] [int] NULL,
[REOD_REASON] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REOD_PRICE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_PRICE] DEFAULT ((0)),
[REOD_ORDERTIME] [datetime] NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_ORDERTIME] DEFAULT (getdate()),
[REOD_ISDEDUCESTORE] [bit] NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_ISDEDUCESTORE] DEFAULT ((0)),
[REOD_DISCOUNTPER] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_DISCOUNTPER] DEFAULT ((0)),
[REOD_TOTALDISCOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_TOTALDISCOUNT] DEFAULT ((0)),
[REOD_CHOICEAMOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_CHOICEAMOUNT] DEFAULT ((0)),
[REOD_TOTALCHOICEAMOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_TOTALCHOICEAMOUNT] DEFAULT ((0)),
[REOD_TOTALAMOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_TOTALAMOUNT] DEFAULT ((0)),
[OBJ_ORDER] [int] NOT NULL,
[OBJ_ORDERNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_MANAGERNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_MANAGER] [int] NULL,
[REOD_NOTE] [nvarchar] (300) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REOD_WAITINGTIME] [int] NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_WAITINGTIME] DEFAULT ((0)),
[REK_AUTOID1] [int] NULL,
[REK_AUTOID2] [int] NULL,
[REK_AUTOID3] [int] NULL,
[REOD_EXCISEPER] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_EXCISEPER] DEFAULT ((0)),
[REOD_EXCISE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REO_EXCISE] DEFAULT ((0)),
[REOD_CUR] [smallint] NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REOD_CUR] DEFAULT ((1)),
[REOD_CURRENCYRATE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REOD_CURRATE] DEFAULT ((0)),
[RSP_POSID] [int] NOT NULL,
[OBJ_RELATE] [int] NULL,
[OBJ_RELATENAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[ATD_AUTOID] [bigint] NULL,
[REOD_VATPER] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REOD_VATPER] DEFAULT ((0)),
[REOD_MONEYVAT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_REOD_MONEYVAT] DEFAULT ((0)),
[RTKI_PARENTID] [bigint] NULL,
[REOD_ISPROMOTION] [bit] NULL CONSTRAINT [DF_RESORDERDETAIL_REOD_ISPROMOTION] DEFAULT ((0)),
[KEY_DISCOUNT] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REOD_ROWVERSION] [timestamp] NOT NULL,
[REOD_DISCOUNTDETAIL] [decimal] (18, 5) NULL,
[REOD_DISCOUNTTICKET] [decimal] (18, 5) NULL,
[REK_AUTOID4] [int] NULL,
[REK_AUTOID5] [int] NULL,
[REK_AUTOID6] [int] NULL,
[ServicesChargePer] [decimal] (18, 5) NULL,
[ServicesChargeAmount] [decimal] (18, 5) NULL,
[Seat] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[TableID] [int] NULL,
[ItemReplaceID] [int] NULL,
[ItemReplaceName] [nvarchar] (1000) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[UomReplaceID] [int] NULL,
[IncludeVAT] [bit] NULL,
[BasePrice] [decimal] (18, 5) NULL,
[IncludeSvcCharge] [bit] NULL,
[REOD_BUYERITEMCODE] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESORDERDETAIL] ADD CONSTRAINT [PK_RESORDERDETAIL] PRIMARY KEY CLUSTERED ([REOD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESORDERDETAIL_PIT] ON [dbo].[RESORDERDETAIL] ([PIT_AUTOID], [REOD_UOM]) INCLUDE ([REO_AUTOID], [PIT_NAME]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESORDERDETAIL_REO] ON [dbo].[RESORDERDETAIL] ([REO_AUTOID]) INCLUDE ([REOD_AUTOID], [REOD_DISCOUNTPER], [REOD_TOTALCHOICEAMOUNT]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_ATDIMENTIONS] FOREIGN KEY ([ATD_AUTOID]) REFERENCES [dbo].[ATDIMENTIONS] ([ATD_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_PUBCURRENCY] FOREIGN KEY ([REOD_CUR]) REFERENCES [dbo].[PUBCURRENCY] ([CUR_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_PUBOBJECT] FOREIGN KEY ([OBJ_ORDER]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_PUBOBJECT1] FOREIGN KEY ([OBJ_RELATE]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_PUBUOM] FOREIGN KEY ([REOD_UOM]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_RESINCIDENTSSALE] FOREIGN KEY ([RIS_AUTOID]) REFERENCES [dbo].[RESINCIDENTSSALE] ([RIS_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_RESKITCHEN] FOREIGN KEY ([REK_AUTOID1]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_RESKITCHEN1] FOREIGN KEY ([REK_AUTOID2]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_RESKITCHEN2] FOREIGN KEY ([REK_AUTOID3]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_RESORDER] FOREIGN KEY ([REO_AUTOID]) REFERENCES [dbo].[RESORDER] ([REO_AUTOID]) ON DELETE CASCADE
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_RESPOS] FOREIGN KEY ([RSP_POSID]) REFERENCES [dbo].[RESPOS] ([RSP_POSID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_RESTICKETITEM] FOREIGN KEY ([RTKI_PARENTID]) REFERENCES [dbo].[RESTICKETITEM] ([RTKI_AUTOID])
GO

SELECT * FROM dbo.RESORDERDETAIL_SET
CREATE TABLE [dbo].[RESORDERDETAIL_SET]
(
[REOS_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[REOD_AUTOID] [bigint] NULL,
[PIT_AUTOID] [int] NOT NULL,
[PIT_ITEMNO] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REOS_QUANTITY] [decimal] (18, 5) NULL CONSTRAINT [DF_RESORDERDETAIL_SET_REOS_QUANTITY] DEFAULT ((1)),
[REOS_UOM] [smallint] NOT NULL,
[REOS_PRICE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESORDERDETAIL_SET_RTID_PRICE] DEFAULT ((0)),
[REOS_LEVEL] [tinyint] NOT NULL CONSTRAINT [DF_RESORDERDETAIL_SET_REOS_LEVEL] DEFAULT ((1)),
[REOS_PARENTID] [bigint] NULL,
[REK_AUTOID1] [int] NULL,
[REK_AUTOID2] [int] NULL,
[REK_AUTOID3] [int] NULL,
[REOS_NOTE] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[REOS_WAITINGTIME] [int] NOT NULL CONSTRAINT [DF_RESORDERDETAIL_SET_REOS_WAITINGTIME] DEFAULT ((0)),
[ATD_AUTOID] [bigint] NULL,
[RSP_POSID] [int] NULL,
[REOS_ROWVESION] [timestamp] NULL,
[REK_AUTOID4] [int] NULL,
[REK_AUTOID5] [int] NULL,
[REK_AUTOID6] [int] NULL,
[ItemReplaceID] [int] NULL,
[ItemReplaceName] [nvarchar] (1000) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[UomReplaceID] [smallint] NULL,
[ChoiceSetID] [int] NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESORDERDETAIL_SET] ADD CONSTRAINT [PK_RESORDERDETAIL_SET] PRIMARY KEY CLUSTERED ([REOS_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESORDERDETAIL_SET_1] ON [dbo].[RESORDERDETAIL_SET] ([REOD_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESORDERDETAIL_SET] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_SET_ATDIMENTIONS] FOREIGN KEY ([ATD_AUTOID]) REFERENCES [dbo].[ATDIMENTIONS] ([ATD_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL_SET] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_SET_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESORDERDETAIL_SET] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_SET_PUBUOM] FOREIGN KEY ([REOS_UOM]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL_SET] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_SET_RESKITCHEN] FOREIGN KEY ([REK_AUTOID1]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL_SET] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_SET_RESKITCHEN1] FOREIGN KEY ([REK_AUTOID2]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL_SET] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_SET_RESKITCHEN2] FOREIGN KEY ([REK_AUTOID3]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESORDERDETAIL_SET] WITH NOCHECK ADD CONSTRAINT [FK_RESORDERDETAIL_SET_RESPOS] FOREIGN KEY ([RSP_POSID]) REFERENCES [dbo].[RESPOS] ([RSP_POSID])
GO


SELECT * FROM dbo.RESTICKETITEM
CREATE TABLE [dbo].[RESTICKETITEM]
(
[RTKI_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[RETK_AUTOID] [bigint] NOT NULL,
[PIT_AUTOID] [int] NOT NULL,
[PIT_ITEMNO] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_NAME] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RTKI_UOM] [smallint] NOT NULL,
[RTKI_QUANTITY] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_QUANTITY] DEFAULT ((1)),
[RIS_AUTOID] [int] NULL,
[RTKI_REASON] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_RELATE] [int] NULL,
[OBJ_RELATENAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RTKI_PRICE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_PRICE] DEFAULT ((0)),
[RTKI_ORDERTIME] [datetime] NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_SALETIME] DEFAULT (getdate()),
[RTKI_ISDEDUCESTORE] [bit] NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_ISDEDUCESTORE] DEFAULT ((0)),
[RTKI_ISPROCESSED] [bit] NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_ISPROCESSED] DEFAULT ((0)),
[RTKI_DISCOUNTPER] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_DISCOUNTPER] DEFAULT ((0)),
[RTKI_DISCOUNTTICKET] [decimal] (18, 5) NULL,
[RTKI_DISCOUNTDETAIL] [decimal] (18, 5) NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_DISCOUNTAMOUNT] DEFAULT ((0)),
[RTKI_TOTALDISCOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_TOTALDISCOUNT] DEFAULT ((0)),
[RTKI_CHOICEAMOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_CHOICEAMOUNT] DEFAULT ((0)),
[RTKI_TOTALCHOICEAMOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_TOTALCHOICEAMOUNT] DEFAULT ((0)),
[RTKI_TOTALAMOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_TOTALAMOUNT] DEFAULT ((0)),
[RTKI_ORDERNO] [varchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_ORDER] [int] NULL,
[OBJ_ORDERNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RTKI_NOTE] [nvarchar] (300) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_MANAGER] [int] NULL,
[OBJ_MANAGERNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RTKI_NUMBERSOFPRINT] [int] NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_NUMBERSOFPRINT] DEFAULT ((0)),
[RTKI_STATUS] [int] NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_STATUS] DEFAULT ((0)),
[RTKI_WAITINGTIME] [int] NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_WAITINGTIME] DEFAULT ((0)),
[RTKI_STARTCOOK] [datetime] NULL,
[RTKI_FINISHTIME] [datetime] NULL,
[RTKI_VATPER] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_VATPER] DEFAULT ((0)),
[RTKI_VATAMOUNT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_VATAMOUNT] DEFAULT ((0)),
[REK_AUTOID1] [int] NULL,
[REK_AUTOID2] [int] NULL,
[REK_AUTOID3] [int] NULL,
[RTKI_VOIDTIME] [datetime] NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_VOIDTIME] DEFAULT (getdate()),
[RTKI_EXCISEPER] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_EXCISEPER] DEFAULT ((0)),
[RTKI_EXCISE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_EXCISE] DEFAULT ((0)),
[RTKI_CUR] [smallint] NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_CUR] DEFAULT ((1)),
[RTKI_BASEPRICE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_BASEPRICE] DEFAULT ((0)),
[RTKI_CURRENCYRATE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_CURRENCYRATE] DEFAULT ((1)),
[RSP_POSID] [int] NOT NULL,
[RTKI_PARENTID] [bigint] NULL,
[ATD_AUTOID] [bigint] NULL,
[RTKI_ROWVERSION] [timestamp] NOT NULL,
[RTKI_ISPROMOTION] [bit] NULL CONSTRAINT [DF_RESTICKETITEM_RTKI_ISPROMOTION] DEFAULT ((0)),
[REK_AUTOID4] [int] NULL,
[REK_AUTOID5] [int] NULL,
[REK_AUTOID6] [int] NULL,
[ServicesChargePer] [decimal] (18, 5) NULL,
[ServicesChargeAmount] [decimal] (18, 5) NULL,
[RTKI_DELITIME] [datetime] NULL,
[Seat] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[TableID] [int] NULL,
[RPC_AUTOID] [bigint] NULL,
[RPC_DEFINEID] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[IncludeVAT] [bit] NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESTICKETITEM] ADD CONSTRAINT [PK_RESTICKETITEM] PRIMARY KEY NONCLUSTERED ([RTKI_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKETITEM] ON [dbo].[RESTICKETITEM] ([PIT_AUTOID], [PIT_NAME], [RTKI_ISPROMOTION], [RTKI_PRICE], [ATD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKETITEM_RETK_AUTOID] ON [dbo].[RESTICKETITEM] ([RETK_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKETITEM_ISPROCESS] ON [dbo].[RESTICKETITEM] ([RTKI_ISPROCESSED], [RTKI_ORDERTIME]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKETITEM1] ON [dbo].[RESTICKETITEM] ([RTKI_PRICE]) INCLUDE ([RETK_AUTOID], [RTKI_TOTALAMOUNT]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKETITEM2] ON [dbo].[RESTICKETITEM] ([RTKI_QUANTITY]) INCLUDE ([RTKI_AUTOID], [RETK_AUTOID], [PIT_AUTOID], [PIT_ITEMNO], [PIT_NAME], [RTKI_UOM], [RIS_AUTOID], [RTKI_PRICE], [RTKI_ORDERTIME], [RTKI_TOTALCHOICEAMOUNT], [RTKI_TOTALAMOUNT], [OBJ_ORDERNAME], [ATD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKETITEM3] ON [dbo].[RESTICKETITEM] ([PIT_AUTOID], [RTKI_QUANTITY], [RTKI_STATUS]) INCLUDE ([RETK_AUTOID], [RTKI_ORDERTIME], [RTKI_ORDERNO]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKETITEM_RTKI_STATUS] ON [dbo].[RESTICKETITEM] ([RTKI_QUANTITY], [RTKI_STATUS]) INCLUDE ([RETK_AUTOID], [PIT_AUTOID], [RTKI_ORDERTIME], [RTKI_ORDERNO]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_ATDIMENTIONS] FOREIGN KEY ([ATD_AUTOID]) REFERENCES [dbo].[ATDIMENTIONS] ([ATD_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_PUBCURRENCY] FOREIGN KEY ([RTKI_CUR]) REFERENCES [dbo].[PUBCURRENCY] ([CUR_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_PUBOBJECT] FOREIGN KEY ([OBJ_RELATE]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_PUBOBJECT1] FOREIGN KEY ([OBJ_ORDER]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_PUBOBJECT2] FOREIGN KEY ([OBJ_MANAGER]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] ADD CONSTRAINT [FK_RESTICKETITEM_PUBOBJECT3] FOREIGN KEY ([OBJ_ORDER]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_PUBUOM] FOREIGN KEY ([RTKI_UOM]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_RESINCIDENTSSALE] FOREIGN KEY ([RIS_AUTOID]) REFERENCES [dbo].[RESINCIDENTSSALE] ([RIS_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_RESKITCHEN] FOREIGN KEY ([REK_AUTOID1]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_RESKITCHEN1] FOREIGN KEY ([REK_AUTOID2]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_RESKITCHEN2] FOREIGN KEY ([REK_AUTOID3]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_RESPOS] FOREIGN KEY ([RSP_POSID]) REFERENCES [dbo].[RESPOS] ([RSP_POSID])
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_RESTICKET] FOREIGN KEY ([RETK_AUTOID]) REFERENCES [dbo].[RESTICKET] ([RETK_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKETITEM] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEM_RESTICKETITEM] FOREIGN KEY ([RTKI_PARENTID]) REFERENCES [dbo].[RESTICKETITEM] ([RTKI_AUTOID]) NOT FOR REPLICATION
GO
ALTER TABLE [dbo].[RESTICKETITEM] NOCHECK CONSTRAINT [FK_RESTICKETITEM_RESTICKET]
GO
EXEC sp_addextendedproperty N'MS_Description', N'Trạng thái món 0:Chưa làm, 1:Đang làm, 2: Xong 3: Trả lại, 4: Không xử lý, 5:Hết hàng; 6: Đã giao cho KH,7: Đã giao tới bàn,8: Hủy món trả hàng,9:Xác nhận sl,10: Chuyển bếp,11: Nhận hàng từ siêu thị, 12:Trả hàng siêu thi', 'SCHEMA', N'dbo', 'TABLE', N'RESTICKETITEM', 'COLUMN', N'RTKI_STATUS'
GO

SELECT * FROM dbo.RESTICKETITEMDETAIL
CREATE TABLE [dbo].[RESTICKETITEMDETAIL]
(
[RTID_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[RTKI_AUTOID] [bigint] NOT NULL,
[PIT_AUTOID] [int] NOT NULL,
[PIT_ITEMNO] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RTID_QUANTITY] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEMDETAIL_RTID_QUANTITY] DEFAULT ((1)),
[RTID_UOM] [smallint] NOT NULL,
[RTID_PRICE] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESTICKETITEMDETAIL_RTID_PRICE] DEFAULT ((0)),
[RTID_LEVEL] [tinyint] NOT NULL CONSTRAINT [DF_RESTICKETITEMDETAIL_LEVEL] DEFAULT ((1)),
[RTID_PARENTID] [bigint] NULL,
[REK_AUTOID1] [int] NULL,
[REK_AUTOID2] [int] NULL,
[REK_AUTOID3] [int] NULL,
[RTID_STATUS] [int] NOT NULL CONSTRAINT [DF_RESTICKETITEMDETAIL_RTID_STATUS] DEFAULT ((0)),
[RTID_NOTE] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RTID_WAITINGTIME] [int] NOT NULL CONSTRAINT [DF_RESTICKETITEMDETAIL_RTID_WAITINGTIME] DEFAULT ((0)),
[RTID_STARTCOOK] [datetime] NULL,
[RTID_FINISHTIME] [datetime] NULL,
[RTID_PRINTED] [bit] NOT NULL CONSTRAINT [DF_RESTICKETITEMDETAIL_RTID_PRINTED] DEFAULT ((0)),
[RTID_NUMBERSOFPRINT] [int] NOT NULL CONSTRAINT [DF_RESTICKETITEMDETAIL_RTID_NUMBERSOFPRINT] DEFAULT ((0)),
[RTID_REPRINT] [bit] NOT NULL CONSTRAINT [DF_RESTICKETITEMDETAIL_RTID_REPRINT] DEFAULT ((0)),
[RIS_AUTOID] [int] NULL,
[RTID_REASON] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_RELATE] [int] NULL,
[OBJ_RELATENAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RTID_VOIDTIME] [datetime] NULL,
[ATD_AUTOID] [bigint] NULL,
[RSP_POSID] [int] NULL,
[RTID_ROWVERSION] [timestamp] NOT NULL,
[REK_AUTOID4] [int] NULL,
[REK_AUTOID5] [int] NULL,
[REK_AUTOID6] [int] NULL,
[RTID_DELITIME] [datetime] NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] ADD CONSTRAINT [PK_RESTICKETITEMDETAIL_1] PRIMARY KEY CLUSTERED ([RTID_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_RESTICKETITEMDETAIL_RTKI_AUTOID] ON [dbo].[RESTICKETITEMDETAIL] ([RTKI_AUTOID]) INCLUDE ([PIT_AUTOID], [RTID_QUANTITY], [RTID_UOM], [REK_AUTOID1], [REK_AUTOID2], [REK_AUTOID3]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_ATDIMENTIONS] FOREIGN KEY ([ATD_AUTOID]) REFERENCES [dbo].[ATDIMENTIONS] ([ATD_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_PUBOBJECT] FOREIGN KEY ([OBJ_RELATE]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_PUBUOM] FOREIGN KEY ([RTID_UOM]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_RESINCIDENTSSALE] FOREIGN KEY ([RIS_AUTOID]) REFERENCES [dbo].[RESINCIDENTSSALE] ([RIS_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_RESKITCHEN] FOREIGN KEY ([REK_AUTOID1]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_RESKITCHEN1] FOREIGN KEY ([REK_AUTOID2]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_RESKITCHEN2] FOREIGN KEY ([REK_AUTOID3]) REFERENCES [dbo].[RESKITCHEN] ([REK_AUTOID])
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_RESPOS] FOREIGN KEY ([RSP_POSID]) REFERENCES [dbo].[RESPOS] ([RSP_POSID])
GO
ALTER TABLE [dbo].[RESTICKETITEMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_RESTICKETITEMDETAIL_RESTICKETITEM] FOREIGN KEY ([RTKI_AUTOID]) REFERENCES [dbo].[RESTICKETITEM] ([RTKI_AUTOID]) ON DELETE CASCADE
GO

SELECT * FROM dbo.RESSETMENUCREATE TABLE [dbo].[RESSETMENU]
(
[RSM_AUTOID] [int] NOT NULL IDENTITY(1, 1),
[PIT_AUTOID1] [int] NOT NULL,
[PIT_AUTOID2] [int] NULL,
[RECC_AUTOID] [int] NULL,
[UOM_AUTOID] [smallint] NULL,
[RSM_QUANTITY] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESSETMENU_RSM_QUANTITY] DEFAULT ((0)),
[RSM_ISDEFAULT] [bit] NOT NULL CONSTRAINT [DF_RESSETMENU_RSM_ISDEFAULT] DEFAULT ((1)),
[RSM_ISCANCHANGE] [bit] NOT NULL CONSTRAINT [DF_RESSETMENU_RSM_ISCANCHANGE] DEFAULT ((0)),
[RSM_DISPLAYORDER] [smallint] NOT NULL CONSTRAINT [DF_RESSETMENU_RSM_DISPLAYORDER] DEFAULT ((0))
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSETMENU] ADD CONSTRAINT [PK_RESSETMENU_1] PRIMARY KEY CLUSTERED ([RSM_AUTOID]) ON [PRIMARY]
GO
CREATE UNIQUE NONCLUSTERED INDEX [IX_RESSETMENU] ON [dbo].[RESSETMENU] ([PIT_AUTOID1], [PIT_AUTOID2], [RECC_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESSETMENU] WITH NOCHECK ADD CONSTRAINT [FK_RESSETMENU_PUBITEMS] FOREIGN KEY ([PIT_AUTOID1]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESSETMENU] WITH NOCHECK ADD CONSTRAINT [FK_RESSETMENU_PUBUOM] FOREIGN KEY ([UOM_AUTOID]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[RESSETMENU] WITH NOCHECK ADD CONSTRAINT [FK_RESSETMENU_RESCHOICECATEGORY] FOREIGN KEY ([RECC_AUTOID]) REFERENCES [dbo].[RESCHOICECATEGORY] ([RECC_AUTOID]) NOT FOR REPLICATION
GO
EXEC sp_addextendedproperty N'MS_Description', N'Loại lựa chọn', 'SCHEMA', N'dbo', 'TABLE', N'RESSETMENU', 'COLUMN', N'RECC_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số lượng', 'SCHEMA', N'dbo', 'TABLE', N'RESSETMENU', 'COLUMN', N'RSM_QUANTITY'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mặc định?', 'SCHEMA', N'dbo', 'TABLE', N'RESSETMENU', 'COLUMN', N'RSM_ISDEFAULT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Có thay đổi?', 'SCHEMA', N'dbo', 'TABLE', N'RESSETMENU', 'COLUMN', N'RSM_ISCANCHANGE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thứ tự trình bày', 'SCHEMA', N'dbo', 'TABLE', N'RESSETMENU', 'COLUMN', N'RSM_DISPLAYORDER'
GO


SELECT * FROM dbo.RESCHOICECATEGORY
CREATE TABLE [dbo].[RESCHOICECATEGORY]
(
[RECC_AUTOID] [int] NOT NULL IDENTITY(1, 1),
[RECC_NAME] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RECC_NAME1] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RECC_NAME2] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RECC_NOTE] [nvarchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RECC_MINCHOICE] [smallint] NOT NULL CONSTRAINT [DF_RESCHOICECATEGORY_RECC_MINCHOICE] DEFAULT ((1)),
[RECC_MAXCHOICE] [smallint] NULL,
[RECC_DISPLAYORDER] [smallint] NULL,
[RECC_ISACTIVE] [bit] NOT NULL CONSTRAINT [DF_RESCHOICECATEGORY_RECC_ISACTIVE] DEFAULT ((1)),
[RECC_ROWVERSION] [timestamp] NOT NULL,
[ItemID] [int] NULL,
[UomID] [int] NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESCHOICECATEGORY] ADD CONSTRAINT [PK_RESCHOICECATEGORY] PRIMARY KEY CLUSTERED ([RECC_AUTOID]) ON [PRIMARY]
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ít nhất', 'SCHEMA', N'dbo', 'TABLE', N'RESCHOICECATEGORY', 'COLUMN', N'RECC_MINCHOICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Nhiều nhất', 'SCHEMA', N'dbo', 'TABLE', N'RESCHOICECATEGORY', 'COLUMN', N'RECC_MAXCHOICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thứ tự trình bày', 'SCHEMA', N'dbo', 'TABLE', N'RESCHOICECATEGORY', 'COLUMN', N'RECC_DISPLAYORDER'
GO


SELECT * FROM RESCHOICESET
CREATE TABLE [dbo].[RESCHOICESET]
(
[RECC_AUTOID] [int] NOT NULL,
[PIT_AUTOID] [int] NOT NULL,
[UOM_AUTOID] [smallint] NOT NULL,
[RECS_QUANTITY] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESCHOICESET_RECS_QUANTITY] DEFAULT ((1)),
[RECS_ISUSEPERCENT] [bit] NOT NULL CONSTRAINT [DF_RESCHOICESET_RECS_ISUSEPERCENT] DEFAULT ((0)),
[RECS_AMOUNT_PERCENT] [decimal] (18, 5) NOT NULL CONSTRAINT [DF_RESCHOICESET_RECS_AMOUNT_PERCENT] DEFAULT ((0)),
[RECS_DISPLAYORDER] [smallint] NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESCHOICESET] ADD CONSTRAINT [PK_RESCHOICESET] PRIMARY KEY CLUSTERED ([RECC_AUTOID], [PIT_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[RESCHOICESET] WITH NOCHECK ADD CONSTRAINT [FK_RESCHOICESET_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[RESCHOICESET] WITH NOCHECK ADD CONSTRAINT [FK_RESCHOICESET_PUBUOM] FOREIGN KEY ([UOM_AUTOID]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[RESCHOICESET] WITH NOCHECK ADD CONSTRAINT [FK_RESCHOICESET_RESCHOICECATEGORY] FOREIGN KEY ([RECC_AUTOID]) REFERENCES [dbo].[RESCHOICECATEGORY] ([RECC_AUTOID]) ON DELETE CASCADE
GO
EXEC sp_addextendedproperty N'MS_Description', N'Sử dụng % hay tiền mặt', 'SCHEMA', N'dbo', 'TABLE', N'RESCHOICESET', 'COLUMN', N'RECS_ISUSEPERCENT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Giá trị tiền hoặc %', 'SCHEMA', N'dbo', 'TABLE', N'RESCHOICESET', 'COLUMN', N'RECS_AMOUNT_PERCENT'
GO

SELECT * FROM dbo.Reservations
CREATE TABLE [dbo].[Reservations]
(
[RV_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[RV_Subject] [nvarchar] (500) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RV_TableList] [varchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RV_ServerList] [varchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_AutoID] [int] NULL,
[OBJ_CustomerName] [nvarchar] (500) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[OBJ_Email] [nvarchar] (150) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_Phone] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[OBJ_Address] [nvarchar] (500) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_CustomerCode] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RV_ReceiveDate] [datetime] NOT NULL CONSTRAINT [DF_Reservations_RV_ReceiveDate] DEFAULT (getdate()),
[OBJ_Receiver] [int] NULL,
[RV_BookingFrom] [datetime] NOT NULL,
[RV_BookingTo] [datetime] NOT NULL,
[RV_ConfirmDate] [datetime] NULL,
[RV_NoOfPax] [smallint] NOT NULL CONSTRAINT [DF_RESERVATIONS_RV_CUSNUMBER] DEFAULT ((1)),
[RV_Adult] [smallint] NULL,
[RV_Children] [smallint] NULL,
[RV_PaxPerTable] [smallint] NULL,
[RV_NoOfTable] [smallint] NULL CONSTRAINT [DF_RESERVATIONS_RV_TABLENUMBER] DEFAULT ((1)),
[RV_DepositAmount] [decimal] (18, 5) NULL,
[RV_Description] [nvarchar] (1000) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RV_PricePerTable] [decimal] (18, 5) NULL,
[RV_AlertTime] [datetime] NULL,
[RV_RemindTime] [smallint] NULL,
[RV_TotalAmount] [decimal] (18, 0) NULL,
[RV_DiscountAmount] [decimal] (18, 0) NULL,
[RV_Status] [smallint] NOT NULL CONSTRAINT [DF_RESERVATIONS_RV_STATUS] DEFAULT ((1)),
[RV_ROWVERSION] [timestamp] NULL,
[RV_Woman] [int] NULL,
[Obj_ReceiverName] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RV_CusLastName] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[Obj_Service] [int] NULL,
[Obj_Service1] [int] NULL,
[Org_AutoId] [int] NOT NULL,
[RDO_DOCUMENTID] [bigint] NULL,
[RV_ReserNumber] [varchar] (20) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[RV_SourceBooking] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RV_Notified] [bit] NULL CONSTRAINT [DF__Reservati__RV_No__03926E11] DEFAULT ((0)),
[RV_DepositReceiptNo] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[RV_DepositDate] [datetime] NULL,
[Obj_ConfirmID] [int] NULL,
[Obj_ConfirmName] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[Obj_CreateBy] [int] NULL,
[Obj_UpdateBy] [int] NULL,
[RV_UpdateDate] [datetime] NULL,
[RV_ServicesChargeAmount] [decimal] (18, 5) NULL,
[RV_VatAmount] [decimal] (18, 5) NULL,
[RV_ChoiceAmount] [decimal] (18, 5) NULL,
[RV_TotalChoiceAmount] [decimal] (18, 5) NULL,
[RV_ExciseAmount] [decimal] (18, 5) NULL,
[RV_SourceBookingID] [int] NULL,
[CreateDate] [datetime] NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[Reservations] ADD CONSTRAINT [PK_RESRESERVATIONS] PRIMARY KEY CLUSTERED ([RV_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_Reservations_5] ON [dbo].[Reservations] ([OBJ_AutoID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_Reservations_3] ON [dbo].[Reservations] ([Org_AutoId], [RV_Status]) INCLUDE ([RV_TableList], [OBJ_CustomerName], [RV_BookingFrom], [RV_BookingTo]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_Reservations_2] ON [dbo].[Reservations] ([Org_AutoId], [RV_TableList], [RV_Status]) INCLUDE ([OBJ_CustomerName], [RV_BookingFrom], [RV_BookingTo]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_Reservations_1] ON [dbo].[Reservations] ([RV_BookingFrom]) INCLUDE ([RV_ROWVERSION]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_Reservations_4] ON [dbo].[Reservations] ([RV_BookingFrom], [RV_Status]) INCLUDE ([RV_ROWVERSION], [Org_AutoId]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[Reservations] ADD CONSTRAINT [FK_Reservations_PUBOBJECT] FOREIGN KEY ([Org_AutoId]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[Reservations] ADD CONSTRAINT [FK_Reservations_PUBOBJECT1] FOREIGN KEY ([OBJ_AutoID]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
ALTER TABLE [dbo].[Reservations] ADD CONSTRAINT [FK_Reservations_PUBOBJECT2] FOREIGN KEY ([OBJ_Receiver]) REFERENCES [dbo].[PUBOBJECT] ([OBJ_AUTOID])
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã KH', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'OBJ_AutoID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tên KH', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'OBJ_CustomerName'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Địa chỉ / Sở thích', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'OBJ_Address'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã KH', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'OBJ_CustomerCode'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ngày tạo', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_ReceiveDate'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Người tạo. Nếu tạo trên Website thì dùng = 3', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'OBJ_Receiver'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thời gian đặt', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_BookingFrom'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thông thường mặc định với nhà hàng = From + 1 tiếng', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_BookingTo'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thời gian xác nhận', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_ConfirmDate'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tổng số lượng khách = SL Người lớn + Trẻ em hoặc SL người / bàn x SL bàn', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_NoOfPax'
GO
EXEC sp_addextendedproperty N'MS_Description', N'SL người lớn', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_Adult'
GO
EXEC sp_addextendedproperty N'MS_Description', N'SL trẻ em', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_Children'
GO
EXEC sp_addextendedproperty N'MS_Description', N'SL người / 1 bàn', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_PaxPerTable'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tổng số bàn', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_NoOfTable'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tiền cọc', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_DepositAmount'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ghi chú', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_Description'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đơn giá 1 bàn', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_PricePerTable'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thời gian cảnh báo', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_AlertTime'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thời gian nhắc', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_RemindTime'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tổng tiền', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_TotalAmount'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Giảm giá', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_DiscountAmount'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Trạng thái 1: Mới đặt; 2: Đã xác nhận; 3: Đã đặt cọc; 4: Đã đến; 5: Hủy; 6: Hoãn', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_Status'
GO
EXEC sp_addextendedproperty N'MS_Description', N'SL khách nữ', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_Woman'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Người nhận', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'Obj_ReceiverName'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Họ của khách', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_CusLastName'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Người phục vụ 1', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'Obj_Service'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Người phục vụ 2', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'Obj_Service1'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã chi nhánh', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'Org_AutoId'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã phiếu cọc', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RDO_DOCUMENTID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã đặt chỗ', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_ReserNumber'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Nguồn đặt chỗ', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_SourceBooking'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đã gửi notify', 'SCHEMA', N'dbo', 'TABLE', N'Reservations', 'COLUMN', N'RV_Notified'
GO

SELECT * FROM dbo.PUBUOM
CREATE TABLE [dbo].[PUBUOM]
(
[UOM_AUTOID] [smallint] NOT NULL IDENTITY(1, 1),
[UOM_NAME] [nvarchar] (150) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[UOM_NAME1] [nvarchar] (150) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[UOM_NAME2] [nvarchar] (150) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[UOM_DESCRIPTION] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[UOM_ISACTIVE] [bit] NULL,
[UOM_Rowversion] [timestamp] NOT NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBUOM] ADD CONSTRAINT [PK_PUBUOM] PRIMARY KEY NONCLUSTERED ([UOM_AUTOID]) ON [PRIMARY]
GO

SELECT * FROM dbo.PUBUOMCHANGE
CREATE TABLE [dbo].[PUBUOMCHANGE]
(
[PUCH_AUTOID] [smallint] NOT NULL IDENTITY(1, 1),
[PIT_AUTOID] [int] NULL,
[UOM_AUTOID] [smallint] NOT NULL,
[PUCH_QUANTITY1] [decimal] (18, 8) NOT NULL CONSTRAINT [DF_PUBUOMCHANGE_PUCH_QUANTITY1] DEFAULT ((1)),
[PUCH_QUANTITYRATE1] [float] NOT NULL CONSTRAINT [DF_PUBUOMCHANGE_PUCH_QUANTITYRATE1] DEFAULT ((1)),
[UOM_AUTOID1] [smallint] NOT NULL,
[PUCH_QUANTITY2] [decimal] (18, 8) NULL,
[PUCH_QUANTITYRATE2] [float] NULL,
[UOM_AUTOID2] [smallint] NULL,
[PUCH_DIMINISHPER1] [decimal] (4, 2) NULL,
[PUCH_DIMINISHPER2] [decimal] (4, 2) NULL,
[PUCH_ISBASE] [bit] NOT NULL CONSTRAINT [DF_PUBUOMCHANGE_PUCH_ISBASE] DEFAULT ((1)),
[PUCH_ISACTIVE] [bit] NULL CONSTRAINT [DF_PUBUOMCHANGE_PUCH_ISACTIVE] DEFAULT ((1)),
[ATD_AUTOID] [bigint] NULL,
[PUCH_Rowversion] [timestamp] NOT NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBUOMCHANGE] ADD CONSTRAINT [PK_PUBUOMCHANGE] PRIMARY KEY CLUSTERED ([PUCH_AUTOID]) ON [PRIMARY]
GO
CREATE UNIQUE NONCLUSTERED INDEX [IX_PUBUOMCHANGE] ON [dbo].[PUBUOMCHANGE] ([PIT_AUTOID], [UOM_AUTOID], [UOM_AUTOID1]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBUOMCHANGE] WITH NOCHECK ADD CONSTRAINT [FK_PUBUOMCHANGE_PUBUOM] FOREIGN KEY ([UOM_AUTOID]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[PUBUOMCHANGE] WITH NOCHECK ADD CONSTRAINT [FK_PUBUOMCHANGE_PUBUOM1] FOREIGN KEY ([UOM_AUTOID1]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[PUBUOMCHANGE] WITH NOCHECK ADD CONSTRAINT [FK_PUBUOMCHANGE_PUBUOM2] FOREIGN KEY ([UOM_AUTOID2]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đơn vị tính quy đổi', 'SCHEMA', N'dbo', 'TABLE', N'PUBUOMCHANGE', 'COLUMN', N'UOM_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đơn vị tính chuẩn thứ nhất', 'SCHEMA', N'dbo', 'TABLE', N'PUBUOMCHANGE', 'COLUMN', N'UOM_AUTOID1'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Đơn vị tính chuẩn thứ 2', 'SCHEMA', N'dbo', 'TABLE', N'PUBUOMCHANGE', 'COLUMN', N'UOM_AUTOID2'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Thuộc tính mặt hàng nếu có', 'SCHEMA', N'dbo', 'TABLE', N'PUBUOMCHANGE', 'COLUMN', N'ATD_AUTOID'
GO



SELECT * FROM dbo.IMP_ITEMUOM
CREATE TABLE [dbo].[IMP_ITEMUOM]
(
[PIT_ITEMNO] [varchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PUCH_QUANTITYRATE1] [numeric] (18, 5) NULL,
[UOM_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PUCH_QUANTITY1] [numeric] (18, 5) NULL,
[UOM_NAME1] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PUCH_ISACTIVE] [bit] NULL
) ON [PRIMARY]
GO

SELECT * FROM dbo.PUBBOM
CREATE TABLE [dbo].[PUBBOM]
(
[BOM_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[PIT_AUTOID] [int] NOT NULL,
[PBV_AUTOID] [smallint] NULL,
[ORG_AUTOID] [int] NULL,
[ST_AUTOID] [smallint] NULL,
[DOTY_AUTOID] [smallint] NULL,
[BOM_BOMNO] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[BOM_REASON] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[OBJ_CREATEBY] [int] NULL,
[BOM_CREATEDATE] [datetime] NULL,
[OBJ_UPDATEBY] [int] NULL,
[BOM_UPDATEDATE] [datetime] NULL,
[OBJ_APROVEBY] [int] NULL,
[BOM_APROVEDATE] [datetime] NULL,
[BOM_DESCRIPTION] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[BOM_APPDATETO] [datetime] NULL,
[BOM_APPDATEFROM] [datetime] NOT NULL,
[BOM_LIMITQUANTITY] [decimal] (18, 5) NULL,
[BOM_MAINPERCENT] [decimal] (5, 2) NULL,
[BOM_OTHERPERCENT] [decimal] (5, 2) NULL,
[BOM_ISACTIVE] [bit] NULL,
[Ccd_AutoId] [bigint] NULL,
[UOM_AUTOID] [int] NULL,
[BOM_Rowversion] [timestamp] NOT NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBBOM] ADD CONSTRAINT [PK_PUBBOM] PRIMARY KEY CLUSTERED ([BOM_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBBOM] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOM_PUBBOMVESION] FOREIGN KEY ([PBV_AUTOID]) REFERENCES [dbo].[PUBBOMVESION] ([PBV_AUTOID])
GO
ALTER TABLE [dbo].[PUBBOM] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOM_PUBDOCUMENTTYPE] FOREIGN KEY ([DOTY_AUTOID]) REFERENCES [dbo].[PUBDOCUMENTTYPE] ([DOTY_AUTOID])
GO
ALTER TABLE [dbo].[PUBBOM] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOM_PUBSTATUS] FOREIGN KEY ([ST_AUTOID]) REFERENCES [dbo].[PUBSTATUS] ([ST_AUTOID])
GO

SELECT * FROM dbo.PUBBOMDETAIL
CREATE TABLE [dbo].[PUBBOMDETAIL]
(
[BOMD_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[BOM_AUTOID] [bigint] NOT NULL,
[ITG_AUTOID] [smallint] NULL,
[ITT_AUTOID] [smallint] NULL,
[PIT_AUTOID] [int] NOT NULL,
[BOMD_DESCRIPTION] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[BOMD_QUANTITY1] [decimal] (18, 5) NOT NULL,
[UOM_AUTOID1] [smallint] NOT NULL,
[BOMD_LOSSPER1] [decimal] (5, 2) NULL,
[BOMD_QUANTITY2] [decimal] (18, 5) NULL,
[UOM_AUTOID2] [smallint] NULL,
[BOMD_LOSSPER2] [decimal] (5, 2) NULL,
[BOMD_BASEQUANTITY1] [decimal] (18, 8) NOT NULL,
[BOM_RATEQUANTITY] [decimal] (18, 5) NOT NULL,
[BOMD_ISSTOCK] [bit] NULL CONSTRAINT [DF_PUBBOMDETAIL_BOMD_ISSTOCK] DEFAULT ((1)),
[BOMD_Rowversion] [timestamp] NOT NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBBOMDETAIL] ADD CONSTRAINT [PK_PUBBOMDETAIL] PRIMARY KEY CLUSTERED ([BOMD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_PUBBOMDETAIL] ON [dbo].[PUBBOMDETAIL] ([BOM_AUTOID], [PIT_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_PUBBOMDETAIL_1] ON [dbo].[PUBBOMDETAIL] ([BOM_AUTOID]) INCLUDE ([PIT_AUTOID], [BOMD_QUANTITY1], [UOM_AUTOID1], [BOMD_LOSSPER1], [BOMD_BASEQUANTITY1], [BOM_RATEQUANTITY]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBBOMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMDETAIL_ITEMTYPE] FOREIGN KEY ([ITT_AUTOID]) REFERENCES [dbo].[ITEMTYPE] ([ITT_AUTOID])
GO
ALTER TABLE [dbo].[PUBBOMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMDETAIL_PUBBOM] FOREIGN KEY ([BOM_AUTOID]) REFERENCES [dbo].[PUBBOM] ([BOM_AUTOID]) ON DELETE CASCADE
GO
ALTER TABLE [dbo].[PUBBOMDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMDETAIL_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số lượng chi tiết của sét ứng với số lượng tỷ lệ của master', 'SCHEMA', N'dbo', 'TABLE', N'PUBBOMDETAIL', 'COLUMN', N'BOMD_QUANTITY1'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số lượng quy đổi về đơn vị tính chuẩn chưa chia cho tỷ lệ  BOM_RATEQUANTITY', 'SCHEMA', N'dbo', 'TABLE', N'PUBBOMDETAIL', 'COLUMN', N'BOMD_BASEQUANTITY1'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số lượng tỷ lệ, số lượng của master', 'SCHEMA', N'dbo', 'TABLE', N'PUBBOMDETAIL', 'COLUMN', N'BOM_RATEQUANTITY'
GO

SELECT * FROM dbo.PUBBOMOUTPUT
CREATE TABLE [dbo].[PUBBOMOUTPUT]
(
[BOMO_AUTOID] [smallint] NOT NULL IDENTITY(1, 1),
[BOM_AUTOID] [bigint] NULL,
[ITG_AUTOID] [smallint] NULL,
[ITT_AUTOID] [smallint] NULL,
[PIT_AUTOID] [int] NULL,
[PIT_ITEMNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PIT_ITEMNO] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[BOMO_DESCRIPTION] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[BOMO_QUANTITY1] [decimal] (10, 2) NULL,
[UOM_AUTOID1] [smallint] NULL,
[BOMO_QUANTITY2] [decimal] (10, 2) NULL,
[UOM_AUTOID2] [smallint] NULL,
[BOMO_PERCENT] [decimal] (5, 2) NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBBOMOUTPUT] ADD CONSTRAINT [PK_PUBBOMOUTPUT] PRIMARY KEY CLUSTERED ([BOMO_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBBOMOUTPUT] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMOUTPUT_CLASSIFIED] FOREIGN KEY ([ITG_AUTOID]) REFERENCES [dbo].[CLASSIFIED] ([ITET_AUTOID])
GO
ALTER TABLE [dbo].[PUBBOMOUTPUT] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMOUTPUT_ITEMTYPE] FOREIGN KEY ([ITT_AUTOID]) REFERENCES [dbo].[ITEMTYPE] ([ITT_AUTOID])
GO
ALTER TABLE [dbo].[PUBBOMOUTPUT] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMOUTPUT_PUBBOM] FOREIGN KEY ([BOM_AUTOID]) REFERENCES [dbo].[PUBBOM] ([BOM_AUTOID])
GO
ALTER TABLE [dbo].[PUBBOMOUTPUT] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMOUTPUT_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO

SELECT * FROM dbo.PUBBOMSUBDETAIL
CREATE TABLE [dbo].[PUBBOMSUBDETAIL]
(
[PBSD_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[BOMD_AUTOID] [bigint] NOT NULL,
[ITG_AUTOID] [smallint] NULL,
[ITT_AUTOID] [smallint] NULL,
[PIT_AUTOID] [int] NOT NULL,
[PIT_ITEMNO] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[PIT_ITEMNAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[PBSD_DESCRIPTION] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PBSD_QUANTITY1] [decimal] (10, 2) NULL,
[UOM_AUTOID1] [smallint] NULL,
[PBSD_LOSSPER1] [decimal] (5, 2) NULL,
[PBSD_QUANTITY2] [decimal] (10, 2) NULL,
[UOM_AUTOID2] [smallint] NULL,
[PBSD_LOSSPER2] [decimal] (5, 2) NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBBOMSUBDETAIL] ADD CONSTRAINT [PK_PUBBOMSUBDETAIL] PRIMARY KEY CLUSTERED ([PBSD_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBBOMSUBDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMSUBDETAIL_CLASSIFIED] FOREIGN KEY ([ITG_AUTOID]) REFERENCES [dbo].[CLASSIFIED] ([ITET_AUTOID])
GO
ALTER TABLE [dbo].[PUBBOMSUBDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMSUBDETAIL_ITEMTYPE] FOREIGN KEY ([ITT_AUTOID]) REFERENCES [dbo].[ITEMTYPE] ([ITT_AUTOID])
GO
ALTER TABLE [dbo].[PUBBOMSUBDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMSUBDETAIL_PUBBOMDETAIL] FOREIGN KEY ([BOMD_AUTOID]) REFERENCES [dbo].[PUBBOMDETAIL] ([BOMD_AUTOID])
GO
ALTER TABLE [dbo].[PUBBOMSUBDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_PUBBOMSUBDETAIL_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO


SELECT * FROM dbo.PUBBOMVESION
CREATE TABLE [dbo].[PUBBOMVESION]
(
[PBV_AUTOID] [smallint] NOT NULL IDENTITY(1, 1),
[PBV_NAME] [nvarchar] (100) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PBV_DESCRIPTION] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[PBV_ISACTIVE] [bit] NULL
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[PUBBOMVESION] ADD CONSTRAINT [PK_PUBBOMVESION] PRIMARY KEY CLUSTERED ([PBV_AUTOID]) ON [PRIMARY]
GO


SELECT * FROM dbo.ICSTOCKJOIN

CREATE TABLE [dbo].[ICSTOCKJOIN]
(
[ICSJ_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[IC_DOCUMENTID] [bigint] NOT NULL,
[IC_DETAILID] [bigint] NULL,
[IC_SUBDETAILID] [bigint] NULL,
[FICI_AUTOID] [smallint] NOT NULL,
[ICOD_AUTOID] [bigint] NULL,
[ICSD_AUTOID] [bigint] NOT NULL,
[ITG_AUTOID] [smallint] NOT NULL,
[PIT_AUTOID] [int] NOT NULL,
[ICSJ_STOCQUANTITY1] [decimal] (25, 9) NULL,
[ICSJ_STOCQUANTITY2] [decimal] (25, 9) NULL,
[ATD_AUTOID] [bigint] NULL,
[ICSJ_TOTALAMOUNT] [decimal] (22, 5) NULL,
[ICSJ_OTHERCOST] [decimal] (18, 5) NULL,
[ICSJ_ACCOUTCOSPRICE] [decimal] (18, 5) NULL,
[ICSJ_DOCUMENTDATE] [datetime] NULL,
[ICSJ_ISADJUSMENT] [bit] NULL,
[ICSJ_PARENTID] [bigint] NULL,
[BomRatePer] [decimal] (18, 5) NULL
) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_6] ON [dbo].[ICSTOCKJOIN] ([FICI_AUTOID], [ICSD_AUTOID]) INCLUDE ([ICOD_AUTOID], [ITG_AUTOID], [PIT_AUTOID], [ICSJ_STOCQUANTITY1], [ICSJ_TOTALAMOUNT], [ICSJ_DOCUMENTDATE]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_5] ON [dbo].[ICSTOCKJOIN] ([FICI_AUTOID], [ICSD_AUTOID], [ICSJ_DOCUMENTDATE]) INCLUDE ([IC_DOCUMENTID], [PIT_AUTOID], [ATD_AUTOID], [ICSJ_STOCQUANTITY1]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_7] ON [dbo].[ICSTOCKJOIN] ([FICI_AUTOID], [ICSJ_DOCUMENTDATE]) INCLUDE ([IC_DOCUMENTID], [ATD_AUTOID], [ICSD_AUTOID], [PIT_AUTOID], [ICSJ_STOCQUANTITY1]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_8] ON [dbo].[ICSTOCKJOIN] ([FICI_AUTOID], [ITG_AUTOID], [PIT_AUTOID]) INCLUDE ([IC_DOCUMENTID], [ATD_AUTOID], [ICSD_AUTOID], [ICSJ_STOCQUANTITY1]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN] ON [dbo].[ICSTOCKJOIN] ([IC_DOCUMENTID], [IC_DETAILID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[ICSTOCKJOIN] ADD CONSTRAINT [PK_ICSTOCKJOIN] PRIMARY KEY NONCLUSTERED ([ICSJ_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_1] ON [dbo].[ICSTOCKJOIN] ([ICOD_AUTOID]) INCLUDE ([ICSD_AUTOID], [PIT_AUTOID], [ICSJ_STOCQUANTITY1], [ICSJ_STOCQUANTITY2], [ATD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_2] ON [dbo].[ICSTOCKJOIN] ([ICSJ_DOCUMENTDATE]) INCLUDE ([IC_DOCUMENTID], [ICSD_AUTOID], [PIT_AUTOID], [ICSJ_STOCQUANTITY1], [ATD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_4] ON [dbo].[ICSTOCKJOIN] ([ICSD_AUTOID]) INCLUDE ([ICSJ_AUTOID], [PIT_AUTOID], [ICSJ_DOCUMENTDATE]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_3] ON [dbo].[ICSTOCKJOIN] ([PIT_AUTOID], [ATD_AUTOID]) INCLUDE ([ICSJ_AUTOID], [IC_DOCUMENTID], [ICOD_AUTOID], [ICSD_AUTOID], [ITG_AUTOID], [ICSJ_STOCQUANTITY1], [ICSJ_TOTALAMOUNT], [ICSJ_OTHERCOST], [ICSJ_ACCOUTCOSPRICE], [ICSJ_DOCUMENTDATE]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_IC_DETAILID] ON [dbo].[ICSTOCKJOIN] ([IC_DETAILID]) INCLUDE ([ICSJ_TOTALAMOUNT], [ICSJ_OTHERCOST], [ICSJ_ACCOUTCOSPRICE]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICSTOCKJOIN_9] ON [dbo].[ICSTOCKJOIN] ([ICSD_AUTOID], [PIT_AUTOID], [ATD_AUTOID]) INCLUDE ([IC_DOCUMENTID], [ICOD_AUTOID], [ITG_AUTOID], [ICSJ_STOCQUANTITY1], [ICSJ_TOTALAMOUNT], [ICSJ_OTHERCOST], [ICSJ_ACCOUTCOSPRICE], [ICSJ_DOCUMENTDATE]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[ICSTOCKJOIN] WITH NOCHECK ADD CONSTRAINT [FK_ICSTOCKJOIN_FINANCYCICLE] FOREIGN KEY ([FICI_AUTOID]) REFERENCES [dbo].[FINANCYCICLE] ([FICI_AUTOID])
GO
ALTER TABLE [dbo].[ICSTOCKJOIN] WITH NOCHECK ADD CONSTRAINT [FK_ICSTOCKJOIN_ICOTHERDIMENTIONS] FOREIGN KEY ([ICOD_AUTOID]) REFERENCES [dbo].[ICOTHERDIMENTIONS] ([ICOD_AUTOID])
GO
ALTER TABLE [dbo].[ICSTOCKJOIN] WITH NOCHECK ADD CONSTRAINT [FK_ICSTOCKJOIN_ICSTOCKDIMENTIONS] FOREIGN KEY ([ICSD_AUTOID]) REFERENCES [dbo].[ICSTOCKDIMENTIONS] ([ICSD_AUTOID])
GO
ALTER TABLE [dbo].[ICSTOCKJOIN] WITH NOCHECK ADD CONSTRAINT [FK_ICSTOCKJOIN_PUBDOCUMENT] FOREIGN KEY ([IC_DOCUMENTID]) REFERENCES [dbo].[PUBDOCUMENT] ([DOC_DOCUMENTID])
GO
ALTER TABLE [dbo].[ICSTOCKJOIN] WITH NOCHECK ADD CONSTRAINT [FK_ICSTOCKJOIN_PUBITEMS] FOREIGN KEY ([PIT_AUTOID]) REFERENCES [dbo].[PUBITEMS] ([PIT_AUTOID]) ON UPDATE CASCADE
GO
ALTER TABLE [dbo].[ICSTOCKJOIN] WITH NOCHECK ADD CONSTRAINT [FK_ICSTOCKJOIN_PUBITEMSGROUP] FOREIGN KEY ([ITG_AUTOID]) REFERENCES [dbo].[PUBITEMSGROUP] ([ITG_AUTOID]) ON UPDATE CASCADE
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã Chứng từ', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'IC_DOCUMENTID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã chi tiết', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'IC_DETAILID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã sub detail', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'IC_SUBDETAILID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Kỳ tài chính', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'FICI_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã other dimention', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ICOD_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã stock dimention', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ICSD_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Phân loại', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ITG_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Mã hàng', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'PIT_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số lượng 1', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ICSJ_STOCQUANTITY1'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Số lượng 2', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ICSJ_STOCQUANTITY2'
GO
EXEC sp_addextendedproperty N'MS_Description', N'MÃ attribute Dimention', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ATD_AUTOID'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Tổng giá trị xuất nhập', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ICSJ_TOTALAMOUNT'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Chi phí khác', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ICSJ_OTHERCOST'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Gí vốn sổ kế toán', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ICSJ_ACCOUTCOSPRICE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'Ngày chứng từ', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ICSJ_DOCUMENTDATE'
GO
EXEC sp_addextendedproperty N'MS_Description', N'1: Điều chỉnh tăng,0: Điều chỉnh giảm', 'SCHEMA', N'dbo', 'TABLE', N'ICSTOCKJOIN', 'COLUMN', N'ICSJ_ISADJUSMENT'
GO

SELECT * FROM dbo.ICINOUTSTOCKDETAIL
CREATE TABLE [dbo].[ICINOUTSTOCKDETAIL]
(
[ICID_AUTOID] [bigint] NOT NULL IDENTITY(1, 1),
[ICIO_DOCUMENTID] [bigint] NOT NULL,
[CUR_AUTOID] [smallint] NULL,
[ITG_AUTOID] [smallint] NOT NULL,
[ITT_AUTOID] [smallint] NULL,
[PIT_AUTOID] [int] NOT NULL,
[PIT_ITEMNO] [varchar] (50) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[PIT_ITEMNAME] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
[ICOD_AUTOID] [bigint] NULL,
[ICSD_AUTOID] [bigint] NOT NULL,
[DOCD_AUTOID] [bigint] NULL,
[ICMD_REQUANTITY] [decimal] (18, 5) NULL,
[ATD_AUTOID] [bigint] NULL,
[ICID_INOUTQUANTITY] [float] NOT NULL,
[UOM_AUTOID] [smallint] NOT NULL,
[ICID_QUANTITY1] [float] NOT NULL,
[ICID_CONVERTQUANTITY1] [float] NOT NULL,
[ICID_STOCKQUANTITY1] [decimal] (25, 9) NULL,
[ICID_QUANTITY2] [float] NULL,
[ICID_CONVERTQUANTITY2] [float] NULL,
[ICID_STOCKQUANTITY2] [decimal] (25, 9) NULL,
[ICID_CURRENCYRATE] [decimal] (18, 5) NULL,
[ICID_UNITPRICE] [decimal] (18, 5) NULL,
[ICID_UNITPRICEBASE] [decimal] (18, 5) NULL,
[ICID_ITEMAMOUNT] [decimal] (18, 5) NULL,
[ICID_ITEMBASEAMOUNT] [decimal] (18, 5) NULL,
[ICID_REDUCEPER] [decimal] (5, 2) NULL,
[ICID_REDUCEAMOUNT] [decimal] (18, 5) NULL,
[ICID_REDUCEBASEAMOUNT] [decimal] (18, 5) NULL,
[ICID_VATTAXPER] [decimal] (5, 2) NULL,
[ICID_VATTAXAMOUNT] [decimal] (18, 5) NULL,
[ICID_VATTAXBASEAMOUNT] [decimal] (18, 5) NULL,
[ICID_EXCISETAXPER] [decimal] (5, 2) NULL,
[ICID_EXCISETAXAMOUNT] [decimal] (18, 5) NULL,
[ICID_EXCISETAXBASEAMOUNT] [decimal] (18, 5) NULL,
[ICID_IMEXPORTTAXPER] [decimal] (5, 2) NULL,
[ICID_IMEXPORTTAXAMOUNT] [decimal] (18, 5) NULL,
[ICID_IMEXPORTTAXBASEAMOUNT] [decimal] (18, 5) NULL,
[ICID_TOTALAMOUNT] [decimal] (18, 5) NULL,
[ICID_TOTALBASEAMOUNT] [decimal] (18, 5) NULL,
[ICID_DESCRIPTION] [nvarchar] (200) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
[ICID_ROWVERSON] [timestamp] NOT NULL,
[TAI_AUTOID] [smallint] NULL,
[WHTO_AUTOID] [smallint] NULL,
[ICID_PARENTID] [bigint] NULL,
[POD_AUTOID] [bigint] NULL,
[BomRatePer] [decimal] (18, 5) NULL
) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICINOUTSTOCKDETAIL] ON [dbo].[ICINOUTSTOCKDETAIL] ([ATD_AUTOID], [CUR_AUTOID], [ICID_EXCISETAXPER], [ITG_AUTOID], [TAI_AUTOID], [UOM_AUTOID], [PIT_AUTOID], [ITT_AUTOID], [ICOD_AUTOID], [ICSD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICINOUTSTOCKDETAIL_1] ON [dbo].[ICINOUTSTOCKDETAIL] ([ICIO_DOCUMENTID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICINOUTSTOCKDETAIL_2] ON [dbo].[ICINOUTSTOCKDETAIL] ([PIT_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICINOUTSTOCKDETAIL_3] ON [dbo].[ICINOUTSTOCKDETAIL] ([DOCD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICINOUTSTOCKDETAIL_4] ON [dbo].[ICINOUTSTOCKDETAIL] ([ICSD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICINOUTSTOCKDETAIL_5] ON [dbo].[ICINOUTSTOCKDETAIL] ([ICOD_AUTOID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICINOUTSTOCKDETAIL_7] ON [dbo].[ICINOUTSTOCKDETAIL] ([PIT_AUTOID], [UOM_AUTOID]) INCLUDE ([ICID_AUTOID], [ICIO_DOCUMENTID]) ON [PRIMARY]
GO
CREATE NONCLUSTERED INDEX [IX_ICINOUTSTOCKDETAIL_6] ON [dbo].[ICINOUTSTOCKDETAIL] ([POD_AUTOID]) INCLUDE ([ICID_INOUTQUANTITY]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[ICINOUTSTOCKDETAIL] ADD CONSTRAINT [PK_ICINOUTSTOCKDETAIL] PRIMARY KEY NONCLUSTERED ([ICID_AUTOID]) ON [PRIMARY]
GO
ALTER TABLE [dbo].[ICINOUTSTOCKDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_ICINOUTS_RELATIONS_ATDIMENT] FOREIGN KEY ([ATD_AUTOID]) REFERENCES [dbo].[ATDIMENTIONS] ([ATD_AUTOID])
GO
ALTER TABLE [dbo].[ICINOUTSTOCKDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_ICINOUTS_RELATIONS_ICSTOCKD] FOREIGN KEY ([ICSD_AUTOID]) REFERENCES [dbo].[ICSTOCKDIMENTIONS] ([ICSD_AUTOID])
GO
ALTER TABLE [dbo].[ICINOUTSTOCKDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_ICINOUTS_RELATIONS_PUBUOM] FOREIGN KEY ([UOM_AUTOID]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO
ALTER TABLE [dbo].[ICINOUTSTOCKDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_ICINOUTSTOCKDETAIL_ICINOUTSTOCK] FOREIGN KEY ([ICIO_DOCUMENTID]) REFERENCES [dbo].[ICINOUTSTOCK] ([ICIO_DOCUMENTID])
GO
ALTER TABLE [dbo].[ICINOUTSTOCKDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_ICINOUTSTOCKDETAIL_PUBCURRENCY] FOREIGN KEY ([CUR_AUTOID]) REFERENCES [dbo].[PUBCURRENCY] ([CUR_AUTOID])
GO
ALTER TABLE [dbo].[ICINOUTSTOCKDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_ICINOUTSTOCKDETAIL_PUBTAXINDEX] FOREIGN KEY ([TAI_AUTOID]) REFERENCES [dbo].[PUBTAXINDEX] ([TAI_AUTOID])
GO
ALTER TABLE [dbo].[ICINOUTSTOCKDETAIL] WITH NOCHECK ADD CONSTRAINT [FK_ICINOUTSTOCKDETAIL_PUBUOM2] FOREIGN KEY ([UOM_AUTOID]) REFERENCES [dbo].[PUBUOM] ([UOM_AUTOID])
GO

