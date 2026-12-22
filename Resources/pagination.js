(function () {
    'use strict';

    document.addEventListener('DOMContentLoaded', function () {
        const table = document.getElementById('IndexUsgTable');
        if (!table || !table.hasAttribute('data-page-size')) return;

        const data = document.getElementById('IndexUsgTable-data');
        const navigation = document.querySelector('.pagination');
        const previous = navigation.querySelector('.pagination-previous');
        const next = navigation.querySelector('.pagination-next');
        const status = navigation.querySelector('.pagination-status');
        const pageSize = Number(table.getAttribute('data-page-size'));
        const rows = JSON.parse(data.textContent).map(html => ({ html, cells: null }));
        const parser = document.createElement('tbody');
        const tbody = table.tBodies[0] || table.createTBody();
        let filtered = rows.slice();
        let page = 0;
        let filter = '';
        let filterColumn = 0;
        let sortedColumn = -1;
        let descending = false;

        const header = tbody.querySelector('tr');
        if (header) {
            const thead = table.createTHead();
            thead.appendChild(header);
        }

        function cellText(row, column) {
            if (!row.cells) {
                parser.innerHTML = row.html;
                row.cells = Array.from(parser.rows[0].cells, cell => cell.textContent || '');
                parser.textContent = '';
            }
            return row.cells[column] || '';
        }

        function render() {
            const start = page * pageSize;
            const end = Math.min(start + pageSize, filtered.length);
            tbody.innerHTML = filtered.slice(start, end).map(row => row.html).join('');
            status.textContent = filtered.length
                ? `Rows ${start + 1}-${end} of ${filtered.length}${filtered.length !== rows.length ? ` (filtered from ${rows.length})` : ''}`
                : `No matching rows${rows.length ? ` (of ${rows.length})` : ''}`;
            previous.disabled = page === 0;
            next.disabled = end >= filtered.length;
        }

        function applyFilter() {
            filtered = filter
                ? rows.filter(row => cellText(row, filterColumn).toLowerCase().indexOf(filter) !== -1)
                : rows.slice();
            page = 0;
            render();
        }

        table.pagination = {
            search: function (value, column) {
                filter = value;
                filterColumn = column;
                applyFilter();
            }
        };

        previous.addEventListener('click', function () {
            if (page > 0) {
                page--;
                render();
            }
        });
        next.addEventListener('click', function () {
            if ((page + 1) * pageSize < filtered.length) {
                page++;
                render();
            }
        });

        if (header && table.classList.contains('sortable')) {
            Array.from(header.cells).forEach(function (cell, column) {
                if (cell.classList.contains('sorttable_nosort')) return;
                cell.tabIndex = 0;
                cell.setAttribute('aria-sort', 'none');

                function sort() {
                    if (sortedColumn === column) {
                        descending = !descending;
                        rows.reverse();
                    } else {
                        sortedColumn = column;
                        descending = false;
                        const typeRows = rows.map(function (row) {
                            return { cells: [{
                                textContent: cellText(row, column),
                                getAttribute: function () { return null; }
                            }] };
                        });
                        const compare = sorttable.guessType({ tBodies: [{ rows: typeRows }] }, 0);
                        const dateSort = compare === sorttable.sort_ddmm || compare === sorttable.sort_mmdd;
                        rows.sort(function (a, b) {
                            const left = cellText(a, column).trim();
                            const right = cellText(b, column).trim();
                            if (dateSort && (!sorttable.DATE_RE.test(left) || !sorttable.DATE_RE.test(right))) {
                                return sorttable.sort_alpha([left], [right]);
                            }
                            return compare([left], [right]);
                        });
                    }
                    Array.from(header.cells).forEach(item => item.setAttribute('aria-sort', 'none'));
                    cell.setAttribute('aria-sort', descending ? 'descending' : 'ascending');
                    applyFilter();
                }

                cell.addEventListener('click', sort);
                cell.addEventListener('keydown', function (event) {
                    if (event.key === 'Enter' || event.key === ' ') {
                        event.preventDefault();
                        sort();
                    }
                });
            });
        }

        render();
        document.getElementById('IndexUsgTable-unavailable').hidden = true;
        navigation.hidden = false;
    });
})();
