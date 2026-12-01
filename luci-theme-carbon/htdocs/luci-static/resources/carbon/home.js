'use strict';
'require baseclass';
'require ui';

/* Inspect the ACL-filtered menu using LuCI's firstchild order. Do not infer a
 * firmware homepage from plugin names or from mere installation of Dashboard. */
return baseclass.extend({
	inspect(tree, root) {
		root = root || 'admin';
		const known = {};
		const visit = (node, path) => {
			ui.menu.getChildren(node).forEach((child) => {
				const key = path ? path + '/' + child.name : child.name;
				known[key] = child;
				visit(child, key);
			});
		};
		if (tree) visit(tree, '');
		const first = (path) => {
			const node = known[path];
			if (!node?.action) return null;
			if (node.action.type !== 'firstchild') return path;
			for (const child of ui.menu.getChildren(node)) {
				if (!child.title || !child.action) continue;
				const key = path + '/' + child.name;
				if (child.action.type === 'firstchild') {
					const leaf = first(key);
					if (leaf) return leaf;
				}
				else if (!child.firstchild_ineligible) return key;
			}
			return null;
		};
		const seen = new Set();
		let path = first(root);
		while (path && !seen.has(path)) {
			seen.add(path);
			const action = known[path].action;
			if (action.type !== 'alias' && action.type !== 'rewrite')
				return { path: path, hasOverview: !!known[root + '/status/overview'] };
			path = Array.isArray(action.path) ? first(action.path.join('/')) : null;
		}
		return { path: null, hasOverview: !!known[root + '/status/overview'] };
	}
});
