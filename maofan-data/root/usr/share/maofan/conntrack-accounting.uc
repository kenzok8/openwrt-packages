'use strict';

const MISSING_FLOW_TTL = 120;
const MAX_MISSING_FLOWS = 4096;

export function sample_conntrack_flow(baselines, key, rx, tx, mono) {
	let prior = baselines[key];
	baselines[key] = [rx, tx, mono];

	if (!prior)
		return [0, 0];

	return [
		rx >= prior[0] ? rx - prior[0] : 0,
		tx >= prior[1] ? tx - prior[1] : 0
	];
};

export function prune_conntrack_flows(baselines, mono) {
	let missing_count = 0;
	for (let key, baseline in baselines) {
		if (baseline[2] == mono)
			continue;
		if (mono - baseline[2] >= MISSING_FLOW_TTL || missing_count >= MAX_MISSING_FLOWS)
			delete baselines[key];
		else
			missing_count++;
	}
};
