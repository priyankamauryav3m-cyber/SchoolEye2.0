/*
    USP_ManageConcessionApproval - Fee Phase 1
    Problem : approval was by ConcStudId only, so a concession of another student / branch could be approved.
    Change  : group, branch, session and student must match; 0 is returned when nothing was approved.
    Callers : ConcessionRepository.ManageConcessionAsync (0 = "No record found" there). Parameters unchanged.
    Rollback: FeePhase1_Rollback.sql
*/
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE [dbo].[USP_ManageConcessionApproval]       
 ( @GroupCode  VARCHAR(10),@BranchCode  VARCHAR(10),@SessionId  Bigint,@StudentId   Bigint,@ConcStudId  int, @ApproveRemarks varchar(50),@ApproveBy varchar(30),@CreatedBy  VARCHAR(50) = NULL  )      
 AS       
 BEGIN       
 DECLARE @Count INT = 0;      
       SELECT @Count = COUNT(ConcStudId) FROM V3M_FIN_DetConcessionMapToStudent      
    WHERE GroupCode = @GroupCode AND BranchCode = @BranchCode  AND SessionId = @SessionId AND StudentId = @StudentId        
    IF (@ConcStudId !=0   AND       
    @CreatedBy IS NOT NULL and @CreatedBy !='')       
    BEGIN          
    UPDATE V3M_FIN_DetConcessionMapToStudent SET Status = 1, ApproveRemarks=@ApproveRemarks,ApproveBy=@ApproveBy,CreatedDate = GETDATE(), CreatedBy = @CreatedBy WHERE ConcStudId = @ConcStudId
    AND GroupCode = @GroupCode AND BranchCode = @BranchCode AND SessionId = @SessionId AND StudentId = @StudentId;    
 IF @@ROWCOUNT > 0 SET @Count = 2; ELSE SET @Count = 0;     
 END     
 SELECT @Count AS Result;      
 END
GO
