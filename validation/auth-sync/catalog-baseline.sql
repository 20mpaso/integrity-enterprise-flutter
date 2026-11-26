CREATE OR REPLACE FUNCTION integrity_private.catalog(p_business uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or not public.is_business_member(p_business) then raise exception 'Business access denied' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'product_name',p.product_name,'sku',p.sku,
 'selling_price',p.selling_price,'minimum_stock',p.minimum_stock,'is_active',p.is_active,
 'quantity',coalesce((select sum(s.quantity_change) from public.stock_movements s where s.business_id=p_business and s.product_id=p.id),0)) order by p.product_name)
 from public.products p where p.business_id=p_business),'[]'::jsonb);
end $function$

