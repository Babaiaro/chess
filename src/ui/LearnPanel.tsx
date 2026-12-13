import type { LearnGroup, LearnItem } from './learn';

interface Props {
  group: LearnGroup;
  onShow: (item: LearnItem) => void;
}

export default function LearnPanel({ group, onShow }: Props) {
  return (
    <div className="panel-body learn">
      <h3>{group.title}</h3>
      <p className="hint">{group.intro}</p>
      <ul className="learn-list">
        {group.items.map((item) => (
          <li key={item.name} className="learn-item">
            <div className="learn-head">
              <div>
                <b>{item.name}</b>
                {item.line && <span className="learn-line">{item.line}</span>}
              </div>
              <button onClick={() => onShow(item)}>{item.how === 'play' ? 'Try it' : 'Show on board'}</button>
            </div>
            <p>{item.about}</p>
            {item.answer && (
              <details>
                <summary>{item.key ? 'Show the answer' : 'What to look for'}</summary>
                <p>{item.answer}</p>
              </details>
            )}
          </li>
        ))}
      </ul>
    </div>
  );
}
