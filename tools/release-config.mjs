// Keep production targets and page settings in release-play.json. Only machine-local paths differ.
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

export function releaseConfig(repo) {
  const config = JSON.parse(fs.readFileSync(path.join(repo, 'tools', 'release-play.json'), 'utf8'));
  if (process.platform === 'win32') return config;
  config.work = path.resolve(process.env.RTSAI_RELEASE_WORK || path.join(repo, 'artifacts', 'play-release'));
  config.dotnet = 'dotnet';
  config.firebaseEnv = [path.join(config.work, 'firebase.env'), 'web/.env.production.local'];
  for (const [key, name] of Object.entries({site:'RTSAI-Web', mod:'RTSAI-Mod', engine:'OpenRA'}))
    config.repos[key] = path.resolve(repo, '..', name);
  const engine = config.repos.engine;
  const remote = execFileSync('git', ['remote'], {cwd: engine, encoding:'utf8'}).split(/\s+/).includes('fork') ? 'fork' : 'origin';
  const url = execFileSync('git', ['remote','get-url',remote], {cwd: engine, encoding:'utf8'}).trim();
  if (!/^(?:https:\/\/github\.com\/|git@github\.com:)alibad\/OpenRA(?:\.git)?$/i.test(url))
    throw Error('Expected the alibad/OpenRA engine fork');
  config.repos.engineBranch = remote + '/main';
  config.cdn.dir = path.join(config.work, 'play-cdn');
  config.cdn.retiredDir = path.join(config.work, 'play-cdn-retired');
  config.inputsRoots = [config.work];
  config.inputsSearch = [path.join(config.work, 'inputs')];
  return config;
}
