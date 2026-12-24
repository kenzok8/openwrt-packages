'use strict';
'require baseclass';
'require ui';

/* Liquid theme menu renderer, based on luci-theme-openwrt-2020's
 * menu-openwrt2020.js (Apache 2.0). Renders the left sidebar into
 * #mainmenu, the mode menu into #modemenu and sub page tabs into
 * #tabmenu. */

/* 一级菜单图标（内联 SVG 矢量，currentColor 跟随菜单文字色/主题色）。
   key 为菜单节点名（luci-base 固定：status/system/services/network/
   vpn/logout），未命中时按标题关键词兜底，再未命中用通用图标。
   所有图形为 24×24 手绘几何，stroke 由外层 <svg> 统一给。 */
const LIQUID_MENU_ICONS = {
	/* 状态：仪表盘（半圆刻度盘 + 指针） */
	status: '<path d="M4.2 17.5a8.5 8.5 0 0 1 15.6 0"/>' +
	        '<path d="M12 17.5l4.4-5.1"/>' +
	        '<circle cx="12" cy="17.5" r="1.3"/>',

	/* 系统：滑杆（两轨 + 实心旋钮） */
	system: '<path d="M4 7.5h16"/><path d="M4 16.5h16"/>' +
	        '<circle cx="9" cy="7.5" r="2.1" fill="currentColor" stroke-width="1.4"/>' +
	        '<circle cx="15" cy="16.5" r="2.1" fill="currentColor" stroke-width="1.4"/>',

	/* 服务：2×2 圆角方格 */
	services: '<rect x="4" y="4" width="6.5" height="6.5" rx="1.8"/>' +
	          '<rect x="13.5" y="4" width="6.5" height="6.5" rx="1.8"/>' +
	          '<rect x="4" y="13.5" width="6.5" height="6.5" rx="1.8"/>' +
	          '<rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.8"/>',

	/* 网络：地球（圆 + 赤道 + 经线椭圆） */
	network: '<circle cx="12" cy="12" r="8"/>' +
	         '<path d="M4.2 12h15.6"/>' +
	         '<ellipse cx="12" cy="12" rx="3.6" ry="8"/>',

	/* VPN：盾牌 + 锁孔 */
	vpn: '<path d="M12 3.2l7 2.8v5.4c0 4.1-2.8 7.4-7 8.9-4.2-1.5-7-4.8-7-8.9V6z"/>' +
	     '<circle cx="12" cy="10.8" r="1.5"/>' +
	     '<path d="M12 12.3v2.3"/>',

	/* 注销：门 + 离开箭头 */
	logout: '<path d="M10 4.5H6.5A2.5 2.5 0 0 0 4 7v10a2.5 2.5 0 0 0 2.5 2.5H10"/>' +
	        '<path d="M14.5 8.5L18 12l-3.5 3.5"/>' +
	        '<path d="M18 12H9.5"/>',

	/* 兜底：四点阵 */
	_default: '<circle cx="8" cy="8" r="1.9" fill="currentColor" stroke="none"/>' +
	          '<circle cx="16" cy="8" r="1.9" fill="currentColor" stroke="none"/>' +
	          '<circle cx="8" cy="16" r="1.9" fill="currentColor" stroke="none"/>' +
	          '<circle cx="16" cy="16" r="1.9" fill="currentColor" stroke="none"/>'
};

/* 抽屉布局判定（与 cascade.css 抽屉块、main.js 同一条，三处同步改）：
   窄屏任意朝向 ≤667px、或竖屏 ≤854px 走抽屉；其余（含横屏大屏手机）
   是桌面固定侧栏，才提供折叠 */
const LIQUID_DRAWER_MQ = '(max-width: 667px), (max-width: 854px) and (orientation: portrait)';

/* 标题关键词兜底：第三方固件可能挂非标准一级节点，
   命中任一关键词即复用语义最接近的图标。 */
const LIQUID_MENU_ICON_RULES = [
	[/logout|log[ _-]?out|退出|注销|登出/i, 'logout'],
	[/status|overview|状态|概览/i,           'status'],
	[/system|系统/i,                          'system'],
	[/service|服务/i,                         'services'],
	[/network|网络/i,                         'network'],
	[/vpn|虚拟专用/i,                         'vpn']
];

return baseclass.extend({
	__init__() {
		ui.menu.load().then((tree) => this.render(tree));
	},

	/* 一级菜单项图标元素：节点名精确匹配 → 标题关键词兜底 → 通用图标 */
	renderMenuIcon(child) {
		let key = Object.prototype.hasOwnProperty.call(LIQUID_MENU_ICONS, child.name)
			? child.name : null;

		if (!key) {
			const hay = [child.name, child.title, _(child.title)].join(' ');
			for (const [re, k] of LIQUID_MENU_ICON_RULES) {
				if (re.test(hay)) {
					key = k;
					break;
				}
			}
		}

		const span = E('span', { 'class': 'liquid-menu-icon', 'aria-hidden': 'true' });
		span.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" ' +
			'stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">' +
			LIQUID_MENU_ICONS[key || '_default'] + '</svg>';
		return span;
	},

	render(tree) {
		let node = tree;
		let url = '';

		this.renderModeMenu(node);

		if (L.env.dispatchpath.length >= 3) {
			for (var i = 0; i < 3 && node; i++) {
				node = node.children[L.env.dispatchpath[i]];
				url = url + (url ? '/' : '') + L.env.dispatchpath[i];
			}

			if (node)
				this.renderTabMenu(node, url);
		}

		document.querySelector('#menubar > .navigation')
			.addEventListener('click', ui.createHandlerFn(this, 'handleSidebarToggle'));

		this.initMenuIndicator();
		this.initMenuToggle();
	},

	/* hover 追踪：一个玻璃滑块平滑跟随鼠标在一级菜单项间移动 */
	initMenuIndicator() {
		const menu = document.querySelector('#mainmenu');

		if (!menu)
			return;

		const indicator = E('div', { 'class': 'liquid-menu-indicator' });
		menu.appendChild(indicator);

		const items = menu.querySelectorAll('ul.mainmenu.l1 > li');

		/* 追踪鼠标位置，供 handleMenuExpand 展开/折叠后重新定位滑块 */
		var self = this;
		self._menu = menu;
		self._indicator = indicator;
		self._lastX = 0;
		self._lastY = 0;

		menu.addEventListener('mousemove', function (ev) {
			self._lastX = ev.clientX;
			self._lastY = ev.clientY;
		});

		menu.addEventListener('mouseleave', function () {
			menu.classList.remove('liquid-menu-hovering');
		});

		const onMenuScroll = function () {
			/* 滚动会改变图标行位置，弹出卡片随之关闭 */
			self.closeSubPop();
			self.closeSettingsPop();
			menu.classList.remove('liquid-menu-hovering');
			menu.querySelectorAll('ul.mainmenu.l2.liquid-sub-hovering').forEach(function (ul) {
				ul.classList.remove('liquid-sub-hovering');
			});
		};
		/* 桌面态滚动发生在列内的列表段，抽屉态滚动发生在侧栏本身：两处都挂 */
		menu.addEventListener('scroll', onMenuScroll);
		menu.querySelectorAll('.liquid-menu-scroll').forEach(function (el) {
			el.addEventListener('scroll', onMenuScroll);
		});

		items.forEach(function (li) {
			li.addEventListener('mouseenter', function () {
				if (li.classList.contains('selected')) {
					/* 当前菜单已有自身高亮，滑块滑到它时不叠加，避免遮挡 */
					menu.classList.remove('liquid-menu-hovering');
					return;
				}

				const a = li.querySelector(':scope > a');
				const menuRect = menu.getBoundingClientRect();
				const aRect = a.getBoundingClientRect();

				indicator.style.transform =
					'translateY(%dpx)'.format(aRect.top - menuRect.top + menu.scrollTop);
				indicator.style.height = '%dpx'.format(aRect.height);
				menu.classList.add('liquid-menu-hovering');
			});
		});

		/* 二级菜单追踪滑块：每个展开的 ul.l2 一个 */
		menu.querySelectorAll('ul.mainmenu.l2').forEach(function (ul) {
			const sub = E('div', { 'class': 'liquid-sub-indicator' });
			ul.appendChild(sub);

			ul.querySelectorAll(':scope > li').forEach(function (li) {
				li.addEventListener('mouseenter', function () {
					if (li.classList.contains('selected')) {
						/* 当前选中项已有胶囊高亮，滑块不叠加 */
						ul.classList.remove('liquid-sub-hovering');
						return;
					}

					const a = li.querySelector(':scope > a');
					const ulRect = ul.getBoundingClientRect();
					const aRect = a.getBoundingClientRect();

					sub.style.transform = 'translateY(%dpx)'.format(aRect.top - ulRect.top);
					sub.style.height = '%dpx'.format(aRect.height);
					ul.classList.add('liquid-sub-hovering');
				});
			});

			ul.addEventListener('mouseleave', function () {
				ul.classList.remove('liquid-sub-hovering');
			});
		});
	},

	/* 展开/折叠后，用当前鼠标位置重新定位一级滑块。
	   点击切换分类时菜单项垂直位移，但鼠标未离开——mouseenter
	   不触发，滑块停留在旧位置。此处用最近的鼠标坐标查出
	   当前悬停的 li 并重算 translateY。 */
	_repositionMenuIndicator() {
		var menu = this._menu;
		var indicator = this._indicator;
		if (!menu || !indicator || !menu.classList.contains('liquid-menu-hovering'))
			return;

		var hovered = document.elementFromPoint(this._lastX, this._lastY);
		if (!hovered)
			return;

		var li = hovered.closest('ul.mainmenu.l1 > li');
		if (!li || li.classList.contains('selected')) {
			menu.classList.remove('liquid-menu-hovering');
			return;
		}

		var a = li.querySelector(':scope > a');
		if (!a)
			return;

		var menuRect = menu.getBoundingClientRect();
		var aRect = a.getBoundingClientRect();
		indicator.style.transform =
			'translateY(%dpx)'.format(aRect.top - menuRect.top + menu.scrollTop);
		indicator.style.height = '%dpx'.format(aRect.height);
	},

	handleMenuExpand(ev) {
		/* 图标 svg 是 <a> 的子元素，点击图标时 ev.target 是 svg/path，
		   优先取监听器所挂的 <a>（currentTarget），再退回 closest */
		const a = ev.currentTarget ||
			(ev.target && ev.target.closest ? ev.target.closest('a') : ev.target);
		const li = a.parentNode;

		/* 折叠态（图标竖条）：点击图标改为在右侧弹出该菜单的二级菜单卡片。
		   没有二级项的条目（如退出登录）放行默认跳转 */
		if (this.menuIsRail()) {
			if (!li._liquidSub || li._liquidSub.length == 0)
				return;
			if (this._popLi === li)
				this.closeSubPop();
			else
				this.openSubPop(li, a);
			ev.preventDefault();
			ev.stopPropagation();
			return;
		}

		this.closeSubPop();
		const ul1 = li.parentNode;
		const ul2 = a.nextElementSibling;

		/* 点击已展开的一级菜单 → 折叠（收起其子菜单） */
		if (li.classList.contains('active') && ul2 && ul2.children.length > 0) {
			li.classList.remove('active');
			a.blur();
			this._repositionMenuIndicator();
			ev.preventDefault();
			ev.stopPropagation();
			return;
		}

		/* 未展开：收起其他已展开的一级菜单，再展开当前 */
		document.querySelectorAll('ul.mainmenu.l1 > li.active').forEach(other => {
			if (other !== li)
				other.classList.remove('active');
		});

		if (!ul2)
			return;

		if (ul2.parentNode.offsetLeft + ul2.offsetWidth <= ul1.offsetLeft + ul1.offsetWidth)
			ul2.classList.add('align-left');

		ul1.classList.add('active');
		li.classList.add('active');
		a.blur();

		/* 展开/折叠后菜单项垂直位移，滑块位置需跟着更新 */
		this._repositionMenuIndicator();

		ev.preventDefault();
		ev.stopPropagation();
	},

	/* ── 侧栏折叠（图标竖条）与二级菜单弹出卡片 ────────────── */

	/* 是否处于折叠竖条态：类只在桌面固定侧栏布局下挂上（抽屉布局不折叠） */
	menuIsRail() {
		const menu = document.querySelector('#mainmenu');
		return !!(menu && menu.classList.contains('is-collapsed'));
	},

	/* 抽屉布局判定：优先 matchMedia（与 CSS 同一条查询），旧环境回退宽度 */
	isDrawerLayout() {
		if (window.matchMedia)
			return window.matchMedia(LIQUID_DRAWER_MQ).matches;
		return window.innerWidth <= 854;
	},

	initMenuToggle() {
		const menu = document.querySelector('#mainmenu');
		if (!menu)
			return;

		this._collapsed = false;
		try {
			this._collapsed = (localStorage.getItem('liquid-menu-collapsed') == '1');
		} catch (e) {}

		const btn = E('button', {
			'class': 'liquid-menu-toggle',
			'type': 'button',
			'title': _('Collapse menu'),
			'aria-label': _('Collapse menu'),
			'aria-expanded': 'true',
			'click': ui.createHandlerFn(this, 'handleMenuToggle')
		});
		btn.innerHTML =
			'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" ' +
			'stroke-width="2" stroke-linecap="round" stroke-linejoin="round" ' +
			'aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg>' +
			'<span class="liquid-menu-toggle-label">' + _('Collapse menu') + '</span>';
		/* 作为侧栏列的最后一行（列表段在其上方独立滚动，二者永不重叠）；
		   透明背景坐在侧栏同一块玻璃上，深色模式下不会与菜单出现色差 */
		menu.appendChild(btn);
		this._toggleBtn = btn;

		this.applyMenuCollapsed();

		this._lastVW = window.innerWidth;
		this._lastVH = window.innerHeight;
		window.addEventListener('resize', () => {
			/* 尺寸没变的 resize（截图、地址栏收起等触发的空事件）不打断
			   当前展开状态，只有真实尺寸变化才收起弹层并重判折叠 */
			if (window.innerWidth === this._lastVW &&
			    window.innerHeight === this._lastVH)
				return;
			this._lastVW = window.innerWidth;
			this._lastVH = window.innerHeight;
			this.closeSubPop();
			this.closeSettingsPop();
			this.applyMenuCollapsed();
		});

		/* 卡片外点击 / Esc 关闭；点击卡片内链接直接跳转不拦截 */
		document.addEventListener('click', (ev) => {
			const t = ev.target;
			if (this._popLi) {
				const pop = document.getElementById('liquid-subpop');
				if (pop && pop.contains(t))
					return;
				if (t && t.closest && t.closest('#mainmenu ul.mainmenu.l1 > li > a'))
					return;
				this.closeSubPop();
			}

			/* 外观设置面板：点面板（颜色区与搜索框都在里面）、唤出按钮之外即关闭 */
			if (this._settingsOpen) {
				const pop = document.getElementById('liquid-settings-pop');
				if (pop && pop.contains(t))
					return;
				if (this._settingsBtn && this._settingsBtn.contains(t))
					return;
				this.closeSettingsPop();
			}
		}, true);

		document.addEventListener('keydown', (ev) => {
			if (ev.key == 'Escape') {
				this.closeSubPop();
				this.closeSettingsPop();
			}
		});

		this.initMenuSettings();
	},

	/* 外观设置按钮：折叠态置于竖条顶部，点击唤出颜色区浮动面板 */
	initMenuSettings() {
		const menu = document.querySelector('#mainmenu');
		if (!menu)
			return;

		const btn = E('button', {
			'class': 'liquid-menu-settings',
			'type': 'button',
			'title': _('Theme settings'),
			'aria-label': _('Theme settings'),
			'aria-expanded': 'false',
			'click': ui.createHandlerFn(this, 'handleMenuSettings')
		});
		btn.innerHTML =
			'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" ' +
			'stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" ' +
			'aria-hidden="true"><circle cx="12" cy="12" r="8.5"/>' +
			'<circle cx="8.8" cy="9.8" r="1.5" fill="currentColor" stroke="none"/>' +
			'<circle cx="15.2" cy="9.8" r="1.5" fill="currentColor" stroke="none"/>' +
			'<circle cx="12" cy="15.4" r="1.5" fill="currentColor" stroke="none"/></svg>';
		menu.insertBefore(btn, menu.firstChild);
		this._settingsBtn = btn;
	},

	handleMenuSettings() {
		if (!this.menuIsRail())
			return;
		if (this._settingsOpen)
			this.closeSettingsPop();
		else
			this.openSettingsPop();
	},

	getSettingsPop() {
		let pop = document.getElementById('liquid-settings-pop');
		if (!pop) {
			pop = E('div', {
				'id': 'liquid-settings-pop',
				'class': 'liquid-pop-menu liquid-settings-pop'
			});
			document.body.appendChild(pop);
		}
		return pop;
	},

	/* 折叠态唤出外观设置面板：把颜色区（以及已存在的搜索框）整体搬进
	   body 级玻璃浮层——事件监听随元素一起保留；关闭时原位搬回侧栏 */
	openSettingsPop() {
		const wrap = document.getElementById('liquid-color-switch');
		if (!wrap)
			return false;

		/* 与二级菜单卡片互斥：唤出设置面板时收起二级卡片 */
		this.closeSubPop();

		const pop = this.getSettingsPop();
		/* 只搬颜色区：折叠弹出不提供搜索，搜索框留在侧栏里（折叠态本就隐藏） */
		pop.appendChild(wrap);
		pop.classList.add('open');
		this._settingsOpen = true;
		if (this._settingsBtn)
			this._settingsBtn.setAttribute('aria-expanded', 'true');
		this._positionSettingsPop();

		/* 面板内容变化（如展开自定义色输入）会撑高：重新夹紧顶部，
		   避免面板底边超出视口 */
		if (window.ResizeObserver) {
			if (this._settingsObs)
				this._settingsObs.disconnect();
			this._settingsObs = new ResizeObserver(() => this._positionSettingsPop());
			this._settingsObs.observe(pop);
		}
		return true;
	},

	/* 面板贴竖条右缘、顶部对齐唤出按钮并夹在视口内 */
	_positionSettingsPop() {
		const pop = document.getElementById('liquid-settings-pop');
		const menu = document.querySelector('#mainmenu');
		if (!pop || !menu)
			return;
		const sb = menu.getBoundingClientRect();
		const rect = this._settingsBtn
			? this._settingsBtn.getBoundingClientRect() : null;
		let top = rect ? rect.top - 4 : 68;
		const h = pop.offsetHeight;
		if (top + h > window.innerHeight - 8)
			top = window.innerHeight - h - 8;
		if (top < 8)
			top = 8;
		pop.style.left = Math.round(sb.width + 8) + 'px';
		pop.style.top = Math.round(top) + 'px';
	},

	/* 展开态开着的搜索框：借搜索按钮自身把状态收干净（main.js 的
	   toggleMenuSearch 走 closeMenuSearch，会清输入、复位过滤与按钮态） */
	closeSearchIfOpen() {
		const box = document.getElementById('liquid-menu-search');
		if (!box || !box.classList.contains('open'))
			return;
		const btn = document.querySelector('.liquid-search-btn');
		if (btn && btn.click)
			btn.click();
	},

	closeSettingsPop() {
		if (this._settingsObs) {
			this._settingsObs.disconnect();
			this._settingsObs = null;
		}
		const pop = document.getElementById('liquid-settings-pop');
		const menu = document.querySelector('#mainmenu');
		if (pop && menu) {
			const wrap = document.getElementById('liquid-color-switch');
			if (wrap)
				menu.insertBefore(wrap, menu.firstChild);
			const search = document.getElementById('liquid-menu-search');
			if (search)
				menu.insertBefore(search, wrap ? wrap.nextSibling : menu.firstChild);
			pop.classList.remove('open');
		}
		this._settingsOpen = false;
		if (this._settingsBtn)
			this._settingsBtn.setAttribute('aria-expanded', 'false');
	},

	handleMenuToggle() {
		this._collapsed = !this._collapsed;
		try {
			localStorage.setItem('liquid-menu-collapsed', this._collapsed ? '1' : '0');
		} catch (e) {}
		this.closeSubPop();
		this.applyMenuCollapsed();
	},

	/* 按状态与视口宽度同步竖条类、按钮形态与图标行 tooltip */
	applyMenuCollapsed() {
		const menu = document.querySelector('#mainmenu');
		if (!menu)
			return;

		const rail = !!this._collapsed && !this.isDrawerLayout();
		menu.classList.toggle('is-collapsed', rail);

		/* 折叠态不提供搜索入口：进入折叠时把还开着的搜索框收回并复位过滤，
		   否则入口被藏起来、过滤残留会让菜单缺项 */
		if (rail)
			this.closeSearchIfOpen();

		const btn = this._toggleBtn;
		if (btn) {
			btn.classList.toggle('is-rail', rail);
			const label = rail ? _('Expand menu') : _('Collapse menu');
			const span = btn.querySelector('.liquid-menu-toggle-label');
			if (span)
				span.textContent = label;
			btn.title = label;
			btn.setAttribute('aria-label', label);
			btn.setAttribute('aria-expanded', rail ? 'false' : 'true');
		}

		menu.querySelectorAll('ul.mainmenu.l1 > li').forEach((li) => {
			const a = li.querySelector(':scope > a');
			if (!a)
				return;
			if (rail)
				a.title = li._liquidLabel || '';
			else
				a.removeAttribute('title');
		});

		if (!rail) {
			this.closeSubPop();
			this.closeSettingsPop();
		}
	},

	getSubPop() {
		let pop = document.getElementById('liquid-subpop');
		if (!pop) {
			pop = E('div', { 'id': 'liquid-subpop', 'class': 'liquid-pop-menu' });
			document.body.appendChild(pop);
		}
		return pop;
	},

	/* 右侧弹出该一级菜单的二级菜单卡片：贴侧栏右缘、垂直对齐图标行、
	   超出视口时上下夹紧；同一图标再点一次即关闭（handleMenuExpand 处理） */
	openSubPop(li, a) {
		const items = li._liquidSub || [];
		if (items.length == 0)
			return false;

		/* 与外观设置面板互斥 */
		this.closeSettingsPop();

		const pop = this.getSubPop();
		const list = E('ul', { 'class': 'liquid-pop-list' });
		items.forEach((it) => {
			list.appendChild(E('li', {}, [
				E('a', { 'href': it.href, 'class': it.selected ? 'selected' : '' }, [it.title])
			]));
		});

		pop.innerHTML = '';
		pop.appendChild(E('div', { 'class': 'liquid-pop-head' },
			[li._liquidLabel || '']));
		pop.appendChild(list);
		pop.classList.add('open');

		const menu = document.querySelector('#mainmenu');
		const sb = menu.getBoundingClientRect();
		const rect = a.getBoundingClientRect();
		const h = pop.offsetHeight;
		let top = rect.top - 4;
		if (top + h > window.innerHeight - 8)
			top = window.innerHeight - h - 8;
		if (top < 8)
			top = 8;
		pop.style.left = Math.round(sb.width + 8) + 'px';
		pop.style.top = Math.round(top) + 'px';

		this._popLi = li;
		return true;
	},

	closeSubPop() {
		const pop = document.getElementById('liquid-subpop');
		if (pop)
			pop.classList.remove('open');
		this._popLi = null;
	},

	renderMainMenu(tree, url, level) {
		const l = (level || 0) + 1;
		const ul = E('ul', { 'class': 'mainmenu l%d'.format(l) });
		const children = ui.menu.getChildren(tree);

		if (children.length == 0 || l > 2)
			return E([]);

		children.forEach(child => {
			/* 当前所在一级菜单：高亮(selected)并展开其二级菜单(active)；
			   其余一级菜单保持收起，点击才展开 */
			const isActive = (L.env.dispatchpath[l] == child.name);
			const activeClass = 'mainmenu-item-%s%s'.format(
				child.name, isActive ? ' selected active' : '');

			const aChildren = [];
			/* 一级菜单项：标题前加语义图标，文字包进 span 供折叠态隐藏 */
			if (l == 1)
				aChildren.push(this.renderMenuIcon(child));
			aChildren.push(l == 1
				? E('span', { 'class': 'liquid-menu-label' }, [_(child.title)])
				: _(child.title));

			const li = E('li', { 'class': activeClass }, [
				E('a', {
					'href': L.url(url, child.name),
					'data-title': child.title,
					'click': (l == 1) ? ui.createHandlerFn(this, 'handleMenuExpand') : ''
				}, aChildren),
				this.renderMainMenu(child, url + '/' + child.name, l)
			]);

			/* 折叠态点图标弹出的二级菜单数据（含选中态与跳转地址） */
			if (l == 1) {
				li._liquidLabel = _(child.title);
				li._liquidSub = ui.menu.getChildren(child).map((sub) => ({
					title: _(sub.title),
					href: L.url(url, child.name, sub.name),
					selected: (L.env.dispatchpath[2] == sub.name)
				}));
			}

			ul.appendChild(li);
		});

		if (l == 1)
			document.querySelector('#mainmenu').appendChild(
				E('div', { 'class': 'liquid-menu-scroll' }, [ ul ]));

		return ul;
	},

	renderModeMenu(tree) {
		const menu = document.querySelector('#modemenu');
		const children = ui.menu.getChildren(tree);

		children.forEach((child, index) => {
			const isActive = L.env.requestpath.length
				? child.name === L.env.requestpath[0]
				: index === 0;

			if (index > 0)
				menu.appendChild(E([], ['\u00a0|\u00a0']));

			menu.appendChild(E('div', { 'class': isActive ? 'active' : '' }, [
				E('a', { href: L.url(child.name) }, [
					_(child.title)
				])
			]));

			if (isActive)
				this.renderMainMenu(child, child.name);
		});

		if (menu.children.length > 1)
			menu.style.display = '';
	},

	renderTabMenu(tree, url, level) {
		const container = document.querySelector('#tabmenu');
		const l = (level || 0) + 1;
		const ul = E('ul', { 'class': 'cbi-tabmenu' });
		const children = ui.menu.getChildren(tree);
		let activeNode = null;

		if (children.length == 0)
			return E([]);

		children.forEach(child => {
			const isActive = (L.env.dispatchpath[l + 2] == child.name);
			const activeClass = isActive ? ' cbi-tab' : '';
			const className = 'tabmenu-item-%s %s'.format(child.name, activeClass);

			ul.appendChild(E('li', { 'class': className }, [
				E('a', { 'href': L.url(url, child.name) }, [
					_(child.title)
				])
			]));

			if (isActive)
				activeNode = child;
		});

		container.appendChild(ul);
		container.style.display = '';

		if (activeNode)
			container.appendChild(this.renderTabMenu(activeNode, url + '/' + activeNode.name, l));

		return ul;
	},

	handleSidebarToggle(ev) {
		const btn = ev.currentTarget;
		const bar = document.querySelector('#mainmenu');

		if (btn.classList.contains('active')) {
			btn.classList.remove('active');
			bar.classList.remove('active');
		}
		else {
			btn.classList.add('active');
			bar.classList.add('active');
		}
	}
});
