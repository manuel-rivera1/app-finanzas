import mongoose from 'mongoose';
import { isOpaqueId } from '../validation.js';
const schema = new mongoose.Schema({
 userId: {type:mongoose.Schema.Types.ObjectId, ref:'User', required:true, index:true},
 clientId: {type:String, trim:true, maxlength:64},
 version: {type:Number, required:true, default:1, min:1},
 clientUpdatedAt: {type:Date, required:true, default:Date.now},
 deletedAt: {type:Date, default:null},
 accountId: {type:mongoose.Schema.Types.ObjectId, ref:'FinanceItem', default:null},
 cardId: {type:mongoose.Schema.Types.ObjectId, ref:'FinanceItem', default:null},
 contactId: {type:String, validate:value => value == null || isOpaqueId(value)},
 reason: {type:String, trim:true, maxlength:120},
 title: {type:String, required:true, trim:true, maxlength:120},
 category: {type:String, required:true, trim:true, maxlength:80},
 description: {type:String, trim:true, maxlength:500, default:''},
 amount: {type:Number, required:true, min:1, max:1000000000000, validate:Number.isSafeInteger},
 income: {type:Boolean, required:true},
 date: {type:String, required:true, validate: v => { if (!/^\d{4}-\d{2}-\d{2}$/.test(v)) return false; const d = new Date(v+'T00:00:00Z'); return !isNaN(d.getTime()) && d.toISOString().slice(0,10)===v; }}
}, {timestamps:true});
schema.index({userId:1,clientUpdatedAt:-1});
schema.index(
 {userId:1,clientId:1},
 {unique:true,partialFilterExpression:{clientId:{$type:'string'}}},
);
export default mongoose.model('Movement',schema);
