import { readFileSync, readdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import solc from 'solc';

const root = new URL('./', import.meta.url);
const sources = {};
for (const directory of ['contracts', '@openzeppelin']) {
  const files = readdirSync(new URL(directory + '/', root), { recursive: true });
  for (const file of files.filter(file => file.endsWith('.sol'))) {
    const path = directory + '/' + file.replaceAll('\\', '/');
    sources[path] = { content: readFileSync(fileURLToPath(new URL(path, root)), 'utf8') };
  }
}

const targets = ['SubscriptionFactory', 'BgoatPresaleToken'];
const outputSelection = Object.fromEntries(targets.map(name => [
  'contracts/src/subscription/' + name + '.sol',
  { [name]: ['abi', 'evm.deployedBytecode.object'] },
]));
const config = {
  language: 'Solidity',
  sources,
  settings: { optimizer: { enabled: true, runs: 200 }, viaIR: true, evmVersion: 'paris', outputSelection },
};
const result = JSON.parse(solc.compile(JSON.stringify(config)));
const errors = result.errors?.filter(item => item.severity === 'error') ?? [];
if (errors.length) throw new Error(errors.map(item => item.formattedMessage).join('\n'));

for (const name of targets) {
  const artifact = result.contracts['contracts/src/subscription/' + name + '.sol'][name];
  console.log(name + ' compiled, runtime bytes ' + artifact.evm.deployedBytecode.object.length / 2);
}
