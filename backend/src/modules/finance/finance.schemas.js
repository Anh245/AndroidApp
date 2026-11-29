import { z } from "zod";
import { date, uuid, money, transactionBody } from "../../validation.js";
export const walletBody = z.object({
 name: z.string().trim().min(1).max(60), type: z.enum(["cash","bank","other"]),
 openingBalance: z.number().int().min(-1_000_000_000_000).max(1_000_000_000_000).default(0),
}).strict();
export const transferBody = z.object({fromWalletId:uuid,toWalletId:uuid,amount:money,
 occurredOn:date,note:z.string().trim().max(500).default("")}).strict()
 .refine(b=>b.fromWalletId!==b.toWalletId,"Chọn hai ví khác nhau.");
export const recurringBody = transactionBody.omit({occurredOn:true}).extend({
 frequency:z.enum(["daily","weekly","monthly"]),nextOn:date,endOn:date.nullable().default(null),
}).refine(b=>!b.endOn || b.endOn>=b.nextOn,"Ngày kết thúc phải sau ngày bắt đầu.");
export const recurringStatus = z.object({enabled:z.boolean()}).strict();
export const reportRange = z.object({from:date,to:date}).strict()
 .refine(b=>b.from<=b.to,"Khoảng ngày không hợp lệ.")
 .refine(b=>(new Date(b.to)-new Date(b.from))/86400000<=730,"Chọn khoảng thời gian tối đa 2 năm.");
