import type { SubscriptionAccess } from '#lib/api/types.ts';

export const subscriptionAccessContext = Symbol('subscription-access');

/** Confirmed AppView access shared by one browser account's feature controls. */
export class SubscriptionAccessState {
	value = $state<SubscriptionAccess>();
	private checking = $state(true);
	private active = true;
	private revision = 0;
	private checkedAt: number | undefined;

	constructor(
		private readonly account: string,
		private readonly did: string,
		private readonly currentAccount: () => string
	) {}

	/** Capture before reading so an older boot or refresh cannot replace newer state. */
	beginRead(
		account = this.account,
		{ background = false } = {}
	): (value: SubscriptionAccess) => boolean {
		if (!this.isCurrent(account)) return () => false;
		const revision = ++this.revision;
		if (!background) this.checking = true;
		return (value) => {
			if (
				!this.isCurrent(account) ||
				revision !== this.revision ||
				value.did !== this.did
			)
				return false;
			this.value = value;
			this.checkedAt = Date.now();
			this.checking = false;
			return true;
		};
	}

	get confirmed() {
		if (this.checking || !this.isCurrent(this.account) || this.needsRefresh())
			return undefined;
		return this.value;
	}

	/** Dates request a server refresh; paid grace/renewal access remains provider-owned. */
	needsRefresh(now = Date.now()): boolean {
		if (this.checking || this.checkedAt === undefined || !this.value)
			return true;
		const endsAt = Date.parse(this.value.accessEndsAt || '');
		return (
			now - this.checkedAt >= 5 * 60_000 ||
			now < this.checkedAt ||
			(Number.isFinite(endsAt) && this.checkedAt < endsAt && endsAt <= now)
		);
	}

	dispose() {
		this.active = false;
		this.checking = true;
		this.revision++;
	}

	private isCurrent(account: string) {
		return (
			this.active &&
			account === this.account &&
			this.currentAccount() === this.account
		);
	}
}
