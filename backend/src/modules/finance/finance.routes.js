import { Router } from "express";
import { uuid } from "../../validation.js";
import { walletBody,transferBody,recurringBody,recurringStatus,reportRange } from "./finance.schemas.js";
import * as finance from "./finance.service.js";
export function financeRoutes(prisma) {
 const router=Router();
 router.get('/wallets',async(req,res)=>res.json(await finance.wallets(prisma,req.user.id)));
 router.post('/wallets',async(req,res)=>res.status(201).json(await finance.saveWallet(prisma,req.user.id,walletBody.parse(req.body))));
 router.put('/wallets/:id',async(req,res)=>res.json(await finance.saveWallet(prisma,req.user.id,walletBody.parse(req.body),uuid.parse(req.params.id))));
 router.delete('/wallets/:id',async(req,res)=>{await finance.deleteWallet(prisma,req.user.id,uuid.parse(req.params.id));res.status(204).end();});
 router.get('/transfers',async(req,res)=>res.json(await finance.transfers(prisma,req.user.id)));
 router.post('/transfers',async(req,res)=>res.status(201).json(await finance.createTransfer(prisma,req.user.id,transferBody.parse(req.body))));
 router.delete('/transfers/:id',async(req,res)=>{await finance.deleteTransfer(prisma,req.user.id,uuid.parse(req.params.id));res.status(204).end();});
 router.get('/recurring',async(req,res)=>res.json(await finance.recurring(prisma,req.user.id)));
 router.post('/recurring/run',async(req,res)=>res.json(await finance.runDue(prisma,req.user.id)));
 router.post('/recurring',async(req,res)=>res.status(201).json(await finance.createRecurring(prisma,req.user.id,recurringBody.parse(req.body))));
 router.put('/recurring/:id',async(req,res)=>res.json(await finance.updateRecurring(prisma,req.user.id,uuid.parse(req.params.id),recurringBody.parse(req.body))));
 router.patch('/recurring/:id',async(req,res)=>res.json(await finance.setRecurring(prisma,req.user.id,uuid.parse(req.params.id),recurringStatus.parse(req.body).enabled)));
 router.delete('/recurring/:id',async(req,res)=>{await finance.deleteRecurring(prisma,req.user.id,uuid.parse(req.params.id));res.status(204).end();});
 router.get('/reports/range',async(req,res)=>res.json(await finance.rangeReport(prisma,req.user.id,reportRange.parse(req.query))));
 router.get('/reports/export',async(req,res)=>{
   const range=reportRange.parse(req.query),report=await finance.rangeReport(prisma,req.user.id,range);
   res.json({filename:`so-chi-tieu-${range.from}-${range.to}.csv`,content:finance.reportCsv(report)});
 });
 return router;
}
