"""Day 113 - Data Pipelines: validate and schedule a dependency DAG."""
from collections import defaultdict, deque
TASKS={
 "extract_orders":[],
 "validate_orders":["extract_orders"],
 "deduplicate_orders":["validate_orders"],
 "build_daily_sales":["deduplicate_orders"],
 "publish_metrics":["build_daily_sales"],
 "extract_customers":[],
 "join_customers":["deduplicate_orders","extract_customers"]
}
def execution_order(tasks):
 indegree={task:len(deps) for task,deps in tasks.items()}
 children=defaultdict(list)
 for task,deps in tasks.items():
  for dep in deps:
   if dep not in tasks: raise ValueError(f"unknown dependency {dep} for {task}")
   children[dep].append(task)
 ready=deque(sorted(k for k,v in indegree.items() if v==0));order=[]
 while ready:
  current=ready.popleft();order.append(current)
  for child in sorted(children[current]):
   indegree[child]-=1
   if indegree[child]==0:ready.append(child)
 if len(order)!=len(tasks):raise ValueError("pipeline contains a dependency cycle")
 return order
if __name__=="__main__":
 for i,task in enumerate(execution_order(TASKS),1):print(i,task)
 print("Tasks without dependency edges can run concurrently.")
