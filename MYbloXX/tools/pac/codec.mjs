export function compactRegex({ exact, scoped }) {
    const root = new Map();
    function add(host, terminal) {
        let node = root;
        for (const char of [...host].reverse().concat('.')) {
            if (!node.has(char)) node.set(char, new Map());
            node = node.get(char);
        }
        node.set(terminal, null);
    }
    for (const host of scoped) add(host, '');
    for (const host of exact) add(host, '$');

    function render(node) {
        if (node.has('')) return '';
        const alternatives = [];
        for (const [char, child] of [...node].sort(([a], [b]) => a.localeCompare(b))) {
            alternatives.push(char === '$' ? '$' : (char === '.' ? '\\.' : char) + render(child));
        }
        return alternatives.length > 1 ? '(?:' + alternatives.join('|') + ')' : alternatives[0] || '';
    }
    return '/^' + render(root) + '/';
}
