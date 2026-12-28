#!/bin/bash
set -o pipefail
# invariant: an export and its restore use the same table names, order and counts (ADR-031).

postgres_databases() {
    echo "select datname from pg_database where datallowconn and not datistemplate order by 1"
}

postgres_counts() {
    printf '%s\n' "
        select format(E'%s/%s.%s\t%s', current_database(), table_schema, table_name,
            (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I',
                table_schema, table_name), false, true, '')))[1]::text)
        from information_schema.tables
        where table_type = 'BASE TABLE' and table_schema not in ('pg_catalog', 'information_schema')
        order by 1"
}

clickhouse_databases() {
    echo "$1 NOT IN ('system', 'INFORMATION_SCHEMA', 'information_schema')"
}

# outside: RESTORE renames a materialized view's inner table. The view reports its own rows.
clickhouse_counts() {
    local scope
    if [ -n "${1:-}" ]; then
        scope="database IN ($1)"
    else
        scope=$(clickhouse_databases database)
    fi
    echo "SELECT concat(database, '.', name), total_rows FROM system.tables
        WHERE $scope AND total_rows IS NOT NULL AND name NOT LIKE '.inner%' ORDER BY 1 FORMAT TSV"
}

sqlite_counts() {
    sqlite3 "$1" "select 'select ' || quote(name) || ', count(*) from \"' || replace(name, '\"', '\"\"') || '\";'
        from sqlite_master where type = 'table' and name not like 'sqlite_%' order by name" |
        sqlite3 -separator '	' "$1"
}
