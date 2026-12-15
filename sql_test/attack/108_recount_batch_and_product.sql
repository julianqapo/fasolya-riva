-- sql_test/attack/108_recount_batch_and_product.sql — the nightly recount fixes a batch and its product's total together (0347).
-- Fails before 0347: RB01 raised (2 - 8 is below 0), RB02 left the product at 4 for two batches of 2 and 10.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- two products: one batch of 10 with 8 damaged (true 2), and the same beside a second batch of 10 (true 12)
CREATE TEMP TABLE t (tag text, p bigint, b bigint);
DO $$ DECLARE g text; p bigint; b bigint; BEGIN
  FOREACH g IN ARRAY ARRAY['one', 'two'] LOOP
    p := (atk.val(atk.owner(901), format($q$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"%s","ar":"-","syr":"-","ku":"-"}', 'kg', false)$q$, g)) ->> 'id')::bigint;
    b := (atk.val(atk.owner(901), format($q$SELECT public.receive_stock(gen_random_uuid(), %s, 10, 1000, 'production')$q$, p)) ->> 'id_product_finish')::bigint;
    PERFORM atk.val(atk.owner(901), format('SELECT public.record_damage(gen_random_uuid(), %s, 8)', b));
    IF g = 'two' THEN PERFORM atk.val(atk.owner(901), format($q$SELECT public.receive_stock(gen_random_uuid(), %s, 10, 1000, 'production')$q$, p)); END IF;
    INSERT INTO t VALUES (g, p, b);
  END LOOP;
END $$;
-- a trigger bug left both batches at 10, their products right (triggers off for the edit)
ALTER TABLE public.product_finish DISABLE TRIGGER USER;
UPDATE public.product_finish SET item_left = 10 WHERE id_business = 901 AND id IN (SELECT b FROM t);
ALTER TABLE public.product_finish ENABLE TRIGGER USER;

SELECT lives_ok(format('SELECT public.fn_reconcile_fix(901, ''batch'', %s)', b), 'RB01 the batch is fixed, product ' || tag) FROM t ORDER BY tag;
SELECT is((SELECT string_agg(trim_scale(f.item_left) || '/' || trim_scale(p.item_left), ' ' ORDER BY t.tag) FROM t
  JOIN public.product_finish f ON f.id_business = 901 AND f.id = t.b JOIN public.product p ON p.id_business = 901 AND p.id = t.p), '2/2 2/12',
  'RB02 batch and product are right after the one step');
SELECT set_config('app.reconcile', '', true);

-- RB03 the product wrong too: counted from its batches in the same step, with its own Log row
ALTER TABLE public.product_finish DISABLE TRIGGER USER;
UPDATE public.product_finish SET item_left = 7 WHERE id_business = 901 AND id = (SELECT b FROM t WHERE tag = 'two');
ALTER TABLE public.product_finish ENABLE TRIGGER USER;
UPDATE public.product SET item_left = 99 WHERE id_business = 901 AND id = (SELECT p FROM t WHERE tag = 'two');
SELECT is(public.fn_reconcile_fix(901, 'batch', (SELECT b FROM t WHERE tag = 'two')), true, 'RB03 fixed');
SELECT is((SELECT item_left FROM public.product WHERE id_business = 901 AND id = (SELECT p FROM t WHERE tag = 'two')), 12::numeric, 'RB03 the product is 12');
SELECT is((SELECT trim_scale((details -> 'old_value' ->> 'item_left')::numeric)::text FROM public.log WHERE id_business = 901 AND table_name = 'product'
  AND record_id = (SELECT p FROM t WHERE tag = 'two') AND details ? 'new_value' ORDER BY id DESC LIMIT 1), '99', 'RB03 its Log row says it was 99');
SELECT set_config('app.reconcile', '', true);
-- RB04 after the recount a sale and a loss still move the product
SELECT atk.allowed(atk.owner(901), format('SELECT public.record_damage(gen_random_uuid(), %s, 1)', b), 'RB04 allowed: 1 damaged') FROM t WHERE tag = 'two';
SELECT is((SELECT item_left FROM public.product WHERE id_business = 901 AND id = (SELECT p FROM t WHERE tag = 'two')), 11::numeric, 'RB04 the product went down to 11');
-- RB05 no login may run the recount
SELECT atk.refused(atk.owner(901), 'SELECT public.fn_reconcile_fix(901, ''product'', 5000)', '42501', 'RB05 the owner calls the recount');
SELECT * FROM finish();
ROLLBACK;
