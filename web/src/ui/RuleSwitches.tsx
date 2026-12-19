import { Toggle } from "./screen-parts";

export const RULES: Record<string, { name: string; help: string }> = {
  startingcash: { name: "Starting credits", help: "Money each player starts with." },
  startingunits: { name: "Starting forces", help: "Units supplied at the start of the match." },
  techlevel: { name: "Available technology", help: "Limits which units and buildings you can produce." },
  explored: { name: "Reveal terrain at start", help: "See the map layout without scouting first." },
  fog: { name: "Fog of war", help: "Hide enemies outside your units’ sight." },
  crates: { name: "Supply crates", help: "Random pickups appear on the battlefield." },
  shortgame: { name: "Base destruction victory", help: "Win without hunting down every remaining enemy unit." },
  factundeploy: { name: "Pack up construction yards", help: "Turn your construction yard back into a mobile construction vehicle." },
};

type Options = Record<string, string>;

export function RuleSwitches({ choices, options, setOptions }: {
  choices: { id: string; name: string; default: string }[];
  options: Options;
  setOptions: (next: Options) => void;
}) {
  return (
    <div className="sk-rule-switches">
      {choices.map(({ id, name, default: fallback }) => (
        <Toggle key={id}
          label={<>{RULES[id]?.name ?? name}{RULES[id] && <small className="sk-rule-help">{RULES[id].help}</small>}</>}
          checked={(options[id] ?? fallback) === "True"}
          onChange={(on) => setOptions({ ...options, [id]: on ? "True" : "False" })} />
      ))}
    </div>
  );
}
