// The words a dictation writes (web/src/ui/feedback/useFeedbackDictation.tsx): phones repeat finished results, and each
// repeat used to be written again (the owner's report of 2 January 2027 arrived with its whole text twice).
import assert from 'node:assert/strict';
import { build } from '../web/node_modules/esbuild/lib/main.js';
const result = await build({ entryPoints: ['web/src/ui/feedback/useFeedbackDictation.tsx'], bundle: true, format: 'esm', write: false, jsx: 'automatic', define: { 'process.env.NODE_ENV': '"test"' } });
const { spokenText } = await import('data:text/javascript;base64,' + Buffer.from(result.outputFiles[0].text).toString('base64'));
const say = (...parts) => spokenText(parts.map((t) => ({ 0: { transcript: t }, isFinal: true })));
assert.equal(say('the mic is still on', ' and then it stops'), 'the mic is still on and then it stops');
assert.equal(say('the mic is still on', 'The mic is still on.'), 'The mic is still on.', 'iOS sends the whole text again at the end');
assert.equal(say('the mic is', 'the mic is still', 'the mic is still on'), 'the mic is still on', 'Android Chrome repeats the words before');
assert.equal(say('no', 'no'), 'no no', 'a short word said twice stays');
assert.equal(say(), '');
console.log('Dictation text passed.');
