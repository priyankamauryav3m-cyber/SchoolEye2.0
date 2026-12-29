--======================================== Student Charvi Sinha   ========================================

--Invoice (demand - cancel)
Select ISNULL(Sum(Amount),0) As Invoice From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and (TransType='DUE' or (TransType='LF' and CrDr='DR'))

--Demand
Select ISNULL(Sum(Amount),0) As Demand From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and (TransType='DUE' or (TransType='LF' and CrDr='DR')) and Amount>0
--Demand cancel
Select ISNULL(-Sum(Amount),0) As DemandCancel From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and (TransType='DUE' or (TransType='LF' and CrDr='DR')) and Amount<0
--Concession
Select ISNULL(-Sum(Amount),0) As Concession From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and TransType in('CON','WO')

--Receipt (receive - cancel)
Select ISNULL(-Sum(Amount),0) As Receipt From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and (TransType in('RECV','ADJ') or (TransType='LF' and CrDr='CR'))

--Receive
Select ISNULL(-Sum(Amount),0) As Receive From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and (TransType in('RECV','ADJ') or (TransType='LF' and CrDr='CR')) 
and ISNULL(EnteredVia,'')<>'Pro_V3M_FIN_CancelStudentReceipt'

--Receive cancel
Select ISNULL(Sum(Amount),0) As ReceiveCancel From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and (TransType in('RECV','ADJ') or (TransType='LF' and CrDr='CR')) 
and EnteredVia='Pro_V3M_FIN_CancelStudentReceipt'

--Adjust (advance se, bina receipt)
Select ISNULL(-Sum(Amount),0) As ADJ From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and (TransType='ADJ' or (TransType='LF' and CrDr='CR' and ISNULL(ReceiptId,0)=0))
--Adjust (advance se, receipt ke andar)
Select ISNULL(Sum(Amount),0) As ADJInReceipt From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and TransType='SB' and ISNULL(ReceiptId,0)>0 and Amount>0 
and ISNULL(EnteredVia,'')<>'Pro_V3M_FIN_CancelStudentReceipt'
--Due
Select ISNULL(Sum(Amount),0) As Due From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and TransType<>'SB'

--Advance balance
Select ISNULL(-Sum(Amount),0) As Advance From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='71' and SessionFor='1043' and IsValid=1 and TransType='SB'


--======================================== Student Roshni Yadav   ========================================
Select * from V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493'  order by 1 desc

--Invoice (demand - cancel)
Select ISNULL(Sum(Amount),0) As Invoice From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and (TransType='DUE' or (TransType='LF' and CrDr='DR'))

--Demand
Select ISNULL(Sum(Amount),0) As Demand From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and (TransType='DUE' or (TransType='LF' and CrDr='DR')) and Amount>0

--Demand cancel
Select ISNULL(-Sum(Amount),0) As DemandCancel From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and (TransType='DUE' or (TransType='LF' and CrDr='DR')) and Amount<0

--Concession
Select ISNULL(-Sum(Amount),0) As Concession From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and TransType in('CON','WO')

--Receipt (receive - cancel)
Select ISNULL(-Sum(Amount),0) As Receipt From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and ISNULL(ReceiptId,0)>0 and (TransType in('RECV','SB') or (TransType='LF' and CrDr='CR'))

--Receive
Select ISNULL(-Sum(Amount),0) As Receive From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and ISNULL(ReceiptId,0)>0 and (TransType in('RECV','SB') or (TransType='LF' and CrDr='CR'))
and ISNULL(EnteredVia,'')<>'Pro_V3M_FIN_CancelStudentReceipt'

--Receive cancel
Select ISNULL(Sum(Amount),0) As ReceiveCancel From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and ISNULL(ReceiptId,0)>0 and (TransType in('RECV','SB') or (TransType='LF' and CrDr='CR'))
and EnteredVia='Pro_V3M_FIN_CancelStudentReceipt'
--Adjust (advance se, bina receipt)
Select ISNULL(-Sum(Amount),0) As ADJ From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and (TransType='ADJ' or (TransType='LF' and CrDr='CR' and ISNULL(ReceiptId,0)=0))

--Adjust (advance se, receipt ke andar)
Select ISNULL(Sum(Amount),0) As ADJInReceipt From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and TransType='SB' and ISNULL(ReceiptId,0)>0 and Amount>0 
and ISNULL(EnteredVia,'')<>'Pro_V3M_FIN_CancelStudentReceipt'

--Due
Select ISNULL(Sum(Amount),0) As Due From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and TransType<>'SB'

--Advance balance
Select ISNULL(-Sum(Amount),0) As Advance From V3M_FIN_FeeHeadLedger where RefType='STUDENT' and RefId='493' and SessionFor='1043' and IsValid=1 and TransType='SB'