import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { seed, type RecordRow } from './data';
const url=import.meta.env.VITE_SUPABASE_URL as string|undefined;
const key=import.meta.env.VITE_SUPABASE_ANON_KEY as string|undefined;
export const live=Boolean(url && key && !url.includes('YOUR_PROJECT') && !key.includes('YOUR_PUBLIC'));
export const supabase:SupabaseClient|null=live?createClient(url!,key!):null;
const storeKey='crumbflow_demo_v1';
export const getDemo=():Record<string,RecordRow[]>=>{
 try {const saved=localStorage.getItem(storeKey);if(saved)return {...seed,...JSON.parse(saved) as Record<string,RecordRow[]>};}catch {/* unavailable */}
 return structuredClone(seed);
};
export const saveDemo=(db:Record<string,RecordRow[]>)=>localStorage.setItem(storeKey,JSON.stringify(db));
export async function fetchTable(table:string):Promise<RecordRow[]>{
 if(!supabase)return getDemo()[table]||[];
 const {data,error}=await supabase.from(table).select('*').order('created_at',{ascending:false}).limit(1000);
 if(error)throw error;
 return (data||[]) as RecordRow[];
}
export async function fetchAll(tables:string[]):Promise<Record<string,RecordRow[]>>{
 if(!supabase)return getDemo();
 const results=await Promise.all(tables.map(async table=>[table,await fetchTable(table)] as const));
 return Object.fromEntries(results);
}
export async function saveRow(table:string,input:Record<string,unknown>,id?:string):Promise<void>{
 if(supabase){const q=id?supabase.from(table).update(input).eq('id',id):supabase.from(table).insert(input);const {error}=await q;if(error)throw error;return;}
 const db=getDemo();const arr=db[table]||[];
 if(id){db[table]=arr.map(r=>r.id===id?{...r,...input}:r);}else{db[table]=[{id:crypto.randomUUID(),...input},...arr];}
 saveDemo(db);
}
export async function deleteRow(table:string,id:string):Promise<void>{
 if(supabase){const {error}=await supabase.from(table).delete().eq('id',id);if(error)throw error;return;}
 const db=getDemo();db[table]=(db[table]||[]).filter(r=>r.id!==id);saveDemo(db);
}
export async function submitOrder(cart:{product_id:string;quantity:number}[],notes:string,customerId?:string):Promise<string>{
 if(supabase){const {data,error}=await supabase.rpc('place_distributor_order',{p_items:cart,p_notes:notes});if(error)throw error;return String(data);}
 if(!customerId)throw Error('A distributor account is required to place a demo order.');
 const db=getDemo();const number=`SO-DEMO-${Date.now().toString().slice(-6)}`;const id=crypto.randomUUID();
 const total=cart.reduce((a,i)=>a+Number(db.products.find(p=>p.id===i.product_id)?.unit_price||0)*i.quantity,0);
 db.sales_orders=[{id,order_number:number,customer_id:customerId,order_date:new Date().toISOString().slice(0,10),status:'confirmed',total_amount:total,notes},...(db.sales_orders||[])];
 db.sales_order_items=[...cart.map(i=>{const p=db.products.find(x=>x.id===i.product_id);const price=Number(p?.unit_price||0);return {id:crypto.randomUUID(),order_id:id,product_id:i.product_id,quantity:i.quantity,unit_price:price,line_total:price*i.quantity};}),...(db.sales_order_items||[])];
 saveDemo(db);return number;
}
