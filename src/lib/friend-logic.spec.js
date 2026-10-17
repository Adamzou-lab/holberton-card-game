import { describe, expect, it } from 'vitest';
import {
	isValidNickname,
	normalizeNickname,
	relationWith,
	splitFriendships
} from './friend-logic.js';

describe('pseudo', () => {
	it('normalise comme le serveur', () => {
		expect(normalizeNickname('  @Adam.Z ')).toBe('adam.z');
		expect(normalizeNickname('@@Léa')).toBe('léa');
	});
	it('valide le format', () => {
		expect(isValidNickname('@adam_z')).toBe(true);
		expect(isValidNickname('ab')).toBe(false);
		expect(isValidNickname('léa')).toBe(false);
		expect(isValidNickname('a'.repeat(21))).toBe(false);
	});
});

const me = 'moi';
const p = (/** @type {string} */ id, username = id) => ({
	id,
	username,
	nickname: id,
	avatar_url: null
});
/** @type {import('./friend-logic.js').Friendship[]} */
const rows = [
	{
		id: 'f1',
		status: 'accepted',
		requester_id: me,
		addressee_id: 'zoe',
		created_at: '',
		requester: p(me),
		addressee: p('zoe', 'Zoé')
	},
	{
		id: 'f2',
		status: 'accepted',
		requester_id: 'ana',
		addressee_id: me,
		created_at: '',
		requester: p('ana', 'Ana'),
		addressee: p(me)
	},
	{
		id: 'f3',
		status: 'pending',
		requester_id: 'leo',
		addressee_id: me,
		created_at: '',
		requester: p('leo', 'Léo'),
		addressee: p(me)
	},
	{
		id: 'f4',
		status: 'pending',
		requester_id: me,
		addressee_id: 'max',
		created_at: '',
		requester: p(me),
		addressee: p('max', 'Max')
	}
];

describe('splitFriendships', () => {
	it('sépare amis, demandes reçues et envoyées, avec l’autre joueur', () => {
		const s = splitFriendships(rows, me);
		expect(s.friends.map((f) => f.player.id)).toEqual(['ana', 'zoe']);
		expect(s.incoming.map((f) => f.player.id)).toEqual(['leo']);
		expect(s.outgoing.map((f) => f.player.id)).toEqual(['max']);
	});
});

describe('relationWith', () => {
	it('décrit la relation avec un autre joueur', () => {
		expect(relationWith(rows, me, 'zoe')).toBe('friend');
		expect(relationWith(rows, me, 'ana')).toBe('friend');
		expect(relationWith(rows, me, 'leo')).toBe('incoming');
		expect(relationWith(rows, me, 'max')).toBe('outgoing');
		expect(relationWith(rows, me, 'inconnu')).toBe('none');
		expect(relationWith(rows, me, me)).toBe('self');
	});
});
