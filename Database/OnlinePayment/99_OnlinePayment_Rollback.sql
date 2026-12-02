IF OBJECT_ID('dbo.V3M_FIN_GetOptionalFeePaymentReceipt', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_GetOptionalFeePaymentReceipt;
GO
IF OBJECT_ID('dbo.V3M_FIN_FailOptionalFeePayment', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_FailOptionalFeePayment;
GO
IF OBJECT_ID('dbo.V3M_FIN_CompleteOptionalFeePayment', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_CompleteOptionalFeePayment;
GO
IF OBJECT_ID('dbo.V3M_FIN_GetOptionalFeeOnlineOrder', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_GetOptionalFeeOnlineOrder;
GO
IF OBJECT_ID('dbo.V3M_FIN_InitiateOptionalFeePayment', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_InitiateOptionalFeePayment;
GO
GO
IF OBJECT_ID('dbo.Usp_GetDefaultSettingValue', 'P') IS NOT NULL
    DROP PROCEDURE dbo.Usp_GetDefaultSettingValue;
GO
IF OBJECT_ID('dbo.V3M_FIN_GetStudentDetailsForOnlinePayment', 'P') IS NOT NULL
    DROP PROCEDURE dbo.V3M_FIN_GetStudentDetailsForOnlinePayment;
GO
