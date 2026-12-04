"""Exercise the ChatGPT bundle patches against package-like trees and release variants."""
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
COPY = 'await j.default.cp(n.cwd,e,{recursive:!0})'
FIXTURE = ('const j={default:fs};async function ese({executorPluginRoot:e,resourcesPath:t})'
           '{let n=await Rc({useWsl:!1,resourcesPath:t});return n==null?null:('
           + COPY + ',process.platform!==`win32`&&(n.command=e),'
           'await j.default.writeFile(e+`/.mcp.json`,`updated`),n)}')


def run_patch(*args):
    return subprocess.run([sys.executable, str(ROOT/'scripts/patch-chatgpt-app'), *args],
                          text=True, capture_output=True)


def watcher_body(quote):
    return ('if(this.disposed)return;if(this.logger.info(' + quote + 'Starting git repo watcher'
            + quote + '),this.n>0)return;this.started=!0}')


PLUGIN_COPY = ('await async function(e,t){if("darwin"===tq().platform)return void await d(e,t);'
               'if("win32"!==tq().platform)return void await tC().cp(e,t,{recursive:!0,verbatimSymlinks:!0});'
               'await w(e,t)}(a,b)')


class ReleaseVariantTest(unittest.TestCase):
    def patched(self, source, patch):
        with tempfile.TemporaryDirectory() as tmp:
            bundle = pathlib.Path(tmp)/'worker.js'
            bundle.write_text(source)
            result = run_patch('--patch', patch, str(bundle))
            return result, bundle.read_text()

    def test_git_watcher_survives_quote_and_parameter_changes(self):
        # Each spelling shipped in a release; two of them broke the old exact match.
        for params, quote in [('', '`'), ('', '"'), ('e=!0', '"'), ('e=!0,t', "'")]:
            with self.subTest(params=params, quote=quote):
                head = f'async start({params}){{'
                source = 'class W{async stop(){}' + head + watcher_body(quote) + '}'
                result, output = self.patched(source, 'git-watcher')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(output, source.replace(head, head + 'return;'))

    def test_git_watcher_does_not_patch_an_unrelated_start_method(self):
        source = ('class A{async start(){this.go()}}class W{async begin(){'
                  + watcher_body('"') + '}')
        result, output = self.patched(source, 'git-watcher')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(output, source)
        # The failure shows the upstream code that must now be matched.
        self.assertIn('async begin(){', result.stderr)

    def test_plugin_copy_survives_minifier_aliases(self):
        variants = [PLUGIN_COPY,
                    PLUGIN_COPY.replace('"win32"!==tq().platform', 'process.platform!==`win32`'),
                    PLUGIN_COPY.replace('tC().cp', 'k.default.cp')]
        for source in variants:
            with self.subTest(source=source):
                result, output = self.patched(source, 'plugin-copy')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('.chmod(p,s.mode|128)', output)
                self.assertIn('})(t);return}', output)
                check = subprocess.run(['node', '-e', 'new (Object.getPrototypeOf(async function(){}).constructor)("a","b","d","w","tq","tC","k",'
                                        '"return "+process.argv[1])', output],
                                       text=True, capture_output=True)
                self.assertEqual(check.returncode, 0, check.stderr)

    def test_all_patches_drop_stale_code_caches_only_for_patched_bundles(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = pathlib.Path(tmp)
            build = app/'.vite/build'
            build.mkdir(parents=True)
            (build/'worker.js').write_text('class W{async start(e=!0){' + watcher_body('"') + '}')
            (build/'main-1.js').write_text(PLUGIN_COPY + ';' + FIXTURE)
            (build/'other.js').write_text('1')
            names = ['worker.js', 'main-1.js', 'other.js']
            for name in names:
                (build/(name + '.owl-cjs-cache')).write_bytes(b'cache')
            (app/'.owl-cjs-cache.json').write_text(
                json.dumps({'.vite/build/' + name: 'digest' for name in names}))
            result = run_patch('--app', str(app))
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(sorted(p.name for p in build.glob('*.owl-cjs-cache')),
                             ['other.js.owl-cjs-cache'])
            self.assertEqual(json.loads((app/'.owl-cjs-cache.json').read_text()),
                             {'.vite/build/other.js': 'digest'})

    def test_one_stale_pattern_fails_everything_and_reports_each(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = pathlib.Path(tmp)
            build = app/'.vite/build'
            build.mkdir(parents=True)
            worker = 'class W{async start(e=!0){' + watcher_body('"') + '}'
            (build/'worker.js').write_text(worker)
            (build/'main-1.js').write_text('unrelated')
            result = run_patch('--app', str(app))
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('plugin-copy: expected exactly one match, found 0', result.stderr)
            self.assertIn('executor: expected exactly one match, found 0', result.stderr)
            self.assertEqual((build/'worker.js').read_text(), worker)


class ExecutorPatchTest(unittest.TestCase):
    def patch(self, bundle):
        return run_patch('--patch', 'executor', str(bundle))

    def test_copy_and_refresh_readonly_private_tree(self):
        self.exercise_copy(FIXTURE)

    def test_copy_and_refresh_with_current_bundle_imports(self):
        fixture = FIXTURE.replace('n==null', 'null==n').replace(
            'j.default.', 'k().'
        ).replace('const j={default:fs};', '')
        self.exercise_copy(fixture)

    def test_copy_and_refresh_with_anonymous_current_helper(self):
        fixture = FIXTURE.replace('n==null', 'null==n').replace(
            'j.default.', 'k().'
        ).replace('const j={default:fs};', '').replace(
            'async function ese(', 'async function('
        )
        self.exercise_copy(fixture)

    def exercise_copy(self, fixture):
        with tempfile.TemporaryDirectory() as tmp:
            bundle = pathlib.Path(tmp)/'main-test.js'
            bundle.write_text(fixture)
            patched = self.patch(bundle)
            self.assertEqual(patched.returncode, 0, patched.stderr)
            harness = r'''
const fs=require('node:fs/promises'),path=require('node:path');
async function main(){
 const root=process.argv[2],src=path.join(root,'source'),dst=path.join(root,'private');
 await fs.mkdir(path.join(src,'.codex-plugin'),{recursive:true});
 await fs.writeFile(path.join(src,'.codex-plugin/plugin.json'),'manifest');
 await fs.writeFile(path.join(src,'.mcp.json'),'original');
 for(const p of ['.codex-plugin/plugin.json','.mcp.json'])await fs.chmod(path.join(src,p),0o444);
 for(const p of ['.codex-plugin',''])await fs.chmod(path.join(src,p),0o555);
 const Rc=async()=>({cwd:src,command:'node'});
 const ese=eval('('+process.env.PATCHED.replace('const j={default:fs};','')+')');
 // The first launch must rewrite the copied manifest; a subsequent launch
 // must overwrite a destination left read-only by an older package.
 await ese({executorPluginRoot:dst});
 for(const p of ['.mcp.json','.codex-plugin/plugin.json','.codex-plugin','']){
   if(!((await fs.stat(path.join(dst,p))).mode&0o200))throw Error('not owner writable: '+p);
 }
 for(const p of ['.mcp.json','.codex-plugin/plugin.json'])await fs.chmod(path.join(dst,p),0o444);
 for(const p of ['.codex-plugin',''])await fs.chmod(path.join(dst,p),0o555);
 await ese({executorPluginRoot:dst});
 if(await fs.readFile(path.join(dst,'.mcp.json'),'utf8')!=='updated')throw Error('rewrite failed');
 // Reject symlinks before copy/write can follow them, including ancestors.
 const external=path.join(root,'external');await fs.writeFile(external,'keep');await fs.chmod(external,0o444);
 async function rejects(destination){
   let rejected=false;try{await ese({executorPluginRoot:destination})}catch(e){rejected=/Unsafe executor plugin/.test(e.message)}
   if(!rejected)throw Error('symlink not rejected: '+destination);
 }
 for(const name of ['untouched-link','.mcp.json']){
   const link=path.join(dst,name);await fs.rm(link,{force:true});await fs.symlink(external,link);
   await rejects(dst);await fs.unlink(link);
 }
 const alias=path.join(root,'alias');await fs.symlink(dst,alias);
 await rejects(alias);await rejects(path.join(alias,'child'));
 await fs.chmod(src,0o755);await fs.symlink(external,path.join(src,'source-link'));
 await rejects(dst);await fs.unlink(path.join(src,'source-link'));await fs.chmod(src,0o555);
 if((await fs.stat(external)).mode&0o200)throw Error('followed symlink');
 if(await fs.readFile(external,'utf8')!=='keep')throw Error('overwrote external file');
 if((await fs.stat(src)).mode&0o200)throw Error('modified source');
 // Permit fixture cleanup even on failure in a root-run test environment.
 for(const p of ['.codex-plugin',''])await fs.chmod(path.join(src,p),0o755);
}
main().catch(e=>{console.error(e);process.exitCode=1});
'''
            import os
            env = dict(os.environ, PATCHED=bundle.read_text())
            # The fixture refers to the same fs alias used in the bundle.
            harness = harness.replace('const Rc=async()', 'const j={default:fs},k=()=>fs;const Rc=async()')
            result = subprocess.run(['node', '-e', harness, 'fixture', tmp],
                                    env=env, text=True, capture_output=True)
            # Always restore directory permissions for TemporaryDirectory cleanup.
            for base, _, _files in os.walk(tmp):
                os.chmod(base, pathlib.Path(base).stat().st_mode | 0o200)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_rejects_missing_or_ambiguous_copy_site_without_writing(self):
        anonymous = FIXTURE.replace('async function ese(', 'async function(')
        for source in ['unrelated', FIXTURE+FIXTURE, anonymous+anonymous,
                       FIXTURE+anonymous,
                       anonymous.replace('executorPluginRoot', 'unrelatedRoot'),
                       FIXTURE.replace('executorPluginRoot', 'unrelatedRoot')]:
            with self.subTest(source=source), tempfile.TemporaryDirectory() as tmp:
                bundle = pathlib.Path(tmp)/'main-test.js'
                bundle.write_text(source)
                self.assertNotEqual(self.patch(bundle).returncode, 0)
                self.assertEqual(bundle.read_text(), source)


if __name__ == '__main__':
    unittest.main()
