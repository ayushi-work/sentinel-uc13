import importlib.util, json, unittest
from pathlib import Path
root=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('renderer',root/'scripts/render-taskdef.py')
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class ArtifactTest(unittest.TestCase):
 def test_stable_and_fault(self):
  env={k:'fixture' for k in ['FAMILY','TASK_CPU','TASK_MEMORY','EXECUTION_ROLE_ARN','TASK_ROLE_ARN','COMMIT_SHA','ADMIN_SECRET_ARN','LOG_GROUP','AWS_REGION']}
  for name,port in [('tests/fixtures/stable-release.json',8080),('tests/fixtures/fault-release.json',9999)]:
   result=m.render(env,json.loads((root/name).read_text()))
   c=result['containerDefinitions'][0];self.assertEqual(c['name'],'gateway');self.assertEqual(c['image'],'<IMAGE1_NAME>')
   self.assertEqual(c['healthCheck']['command'],['CMD','/gateway','healthcheck'])
   e={v['name']:v['value'] for v in c['environment']};self.assertTrue(e['PRODUCTS_UPSTREAMS'].endswith(':'+str(port)))
  selected=json.loads((root/'deploy/release.json').read_text())
  allowed=[json.loads((root/name).read_text()) for name in ('tests/fixtures/stable-release.json','tests/fixtures/fault-release.json')]
  self.assertIn(selected,allowed)
 def test_missing_environment_fails(self):
  with self.assertRaises(KeyError):m.render({},json.loads((root/'deploy/release.json').read_text()))
if __name__=='__main__':unittest.main()
