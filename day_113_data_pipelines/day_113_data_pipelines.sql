CREATE TABLE IF NOT EXISTS pipeline_tasks(
 task_name TEXT PRIMARY KEY,task_type TEXT NOT NULL CHECK(task_type IN('BATCH','STREAM','QUALITY','PUBLISH')),
 task_status TEXT NOT NULL DEFAULT 'PENDING' CHECK(task_status IN('PENDING','RUNNING','SUCCEEDED','FAILED','SKIPPED')),
 idempotency_key TEXT UNIQUE,updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW());
CREATE TABLE IF NOT EXISTS pipeline_dependencies(
 task_name TEXT REFERENCES pipeline_tasks(task_name),depends_on TEXT REFERENCES pipeline_tasks(task_name),
 PRIMARY KEY(task_name,depends_on),CHECK(task_name<>depends_on));
INSERT INTO pipeline_tasks(task_name,task_type) VALUES
('extract_orders','BATCH'),('validate_orders','QUALITY'),('deduplicate_orders','BATCH'),
('build_daily_sales','BATCH'),('publish_metrics','PUBLISH'),('extract_customers','BATCH'),('join_customers','BATCH')
ON CONFLICT DO NOTHING;
INSERT INTO pipeline_dependencies VALUES
('validate_orders','extract_orders'),('deduplicate_orders','validate_orders'),
('build_daily_sales','deduplicate_orders'),('publish_metrics','build_daily_sales'),
('join_customers','deduplicate_orders'),('join_customers','extract_customers') ON CONFLICT DO NOTHING;
-- Tasks whose prerequisites have all succeeded are eligible to run.
SELECT t.task_name FROM pipeline_tasks t WHERE t.task_status='PENDING'
AND NOT EXISTS(SELECT 1 FROM pipeline_dependencies d JOIN pipeline_tasks p ON p.task_name=d.depends_on
 WHERE d.task_name=t.task_name AND p.task_status<>'SUCCEEDED') ORDER BY t.task_name;
UPDATE pipeline_tasks SET task_status='SUCCEEDED',updated_at=NOW()
WHERE task_name='extract_orders' AND task_status IN('PENDING','RUNNING');