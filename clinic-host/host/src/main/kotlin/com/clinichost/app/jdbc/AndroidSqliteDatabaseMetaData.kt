package com.clinichost.app.jdbc

import java.sql.Connection
import java.sql.DatabaseMetaData
import java.sql.ResultSet
import java.sql.RowIdLifetime
import java.sql.SQLException
import java.sql.SQLFeatureNotSupportedException

/**
 * Reports itself as SQLite so Exposed's dialect auto-detection (`Database.connect(dataSource)`
 * inspects `connection.metaData.databaseProductName`) picks the SQLite dialect — the one thing
 * here that actually matters functionally. Everything else is either a fixed, conservative
 * capability answer or [SQLFeatureNotSupportedException] for schema-introspection features
 * Exposed doesn't need against an already-migrated database (migrations here are hand-written
 * raw SQL, not `SchemaUtils.create()`).
 */
class AndroidSqliteDatabaseMetaData(private val connection: Connection) : DatabaseMetaData {

    override fun getConnection(): Connection = connection

    override fun getDatabaseProductName(): String = "SQLite"
    override fun getDatabaseProductVersion(): String = "3"
    override fun getDatabaseMajorVersion(): Int = 3
    override fun getDatabaseMinorVersion(): Int = 0
    override fun getDriverName(): String = "AndroidSqliteJdbc"
    override fun getDriverVersion(): String = "1.0"
    override fun getDriverMajorVersion(): Int = 1
    override fun getDriverMinorVersion(): Int = 0
    override fun getJDBCMajorVersion(): Int = 4
    override fun getJDBCMinorVersion(): Int = 2
    override fun getURL(): String = "jdbc:sqlite:android"
    override fun getUserName(): String = ""

    override fun getIdentifierQuoteString(): String = "\""
    override fun getSearchStringEscape(): String = "\\"
    override fun getExtraNameCharacters(): String = ""
    override fun getSQLKeywords(): String = ""
    override fun getNumericFunctions(): String = ""
    override fun getStringFunctions(): String = ""
    override fun getSystemFunctions(): String = ""
    override fun getTimeDateFunctions(): String = ""
    override fun getCatalogSeparator(): String = "."
    override fun getCatalogTerm(): String = "catalog"
    override fun getSchemaTerm(): String = "schema"
    override fun getProcedureTerm(): String = "procedure"

    override fun isReadOnly(): Boolean = false
    override fun allProceduresAreCallable(): Boolean = true
    override fun allTablesAreSelectable(): Boolean = true
    override fun nullsAreSortedHigh(): Boolean = false
    override fun nullsAreSortedLow(): Boolean = true
    override fun nullsAreSortedAtStart(): Boolean = false
    override fun nullsAreSortedAtEnd(): Boolean = false
    override fun nullPlusNonNullIsNull(): Boolean = true
    override fun usesLocalFiles(): Boolean = true
    override fun usesLocalFilePerTable(): Boolean = false

    override fun supportsMixedCaseIdentifiers(): Boolean = true
    override fun storesUpperCaseIdentifiers(): Boolean = false
    override fun storesLowerCaseIdentifiers(): Boolean = false
    override fun storesMixedCaseIdentifiers(): Boolean = true
    override fun supportsMixedCaseQuotedIdentifiers(): Boolean = true
    override fun storesUpperCaseQuotedIdentifiers(): Boolean = false
    override fun storesLowerCaseQuotedIdentifiers(): Boolean = false
    override fun storesMixedCaseQuotedIdentifiers(): Boolean = true

    override fun supportsAlterTableWithAddColumn(): Boolean = true
    override fun supportsAlterTableWithDropColumn(): Boolean = false
    override fun supportsColumnAliasing(): Boolean = true
    override fun supportsConvert(): Boolean = false
    override fun supportsConvert(fromType: Int, toType: Int): Boolean = false
    override fun supportsTableCorrelationNames(): Boolean = true
    override fun supportsDifferentTableCorrelationNames(): Boolean = true
    override fun supportsExpressionsInOrderBy(): Boolean = true
    override fun supportsOrderByUnrelated(): Boolean = true
    override fun supportsGroupBy(): Boolean = true
    override fun supportsGroupByUnrelated(): Boolean = true
    override fun supportsGroupByBeyondSelect(): Boolean = true
    override fun supportsLikeEscapeClause(): Boolean = true
    override fun supportsMultipleResultSets(): Boolean = false
    override fun supportsMultipleTransactions(): Boolean = false
    override fun supportsNonNullableColumns(): Boolean = true
    override fun supportsMinimumSQLGrammar(): Boolean = true
    override fun supportsCoreSQLGrammar(): Boolean = true
    override fun supportsExtendedSQLGrammar(): Boolean = false
    override fun supportsANSI92EntryLevelSQL(): Boolean = true
    override fun supportsANSI92IntermediateSQL(): Boolean = false
    override fun supportsANSI92FullSQL(): Boolean = false
    override fun supportsIntegrityEnhancementFacility(): Boolean = true
    override fun supportsOuterJoins(): Boolean = true
    override fun supportsFullOuterJoins(): Boolean = false
    override fun supportsLimitedOuterJoins(): Boolean = true

    override fun supportsSchemasInDataManipulation(): Boolean = false
    override fun supportsSchemasInProcedureCalls(): Boolean = false
    override fun supportsSchemasInTableDefinitions(): Boolean = false
    override fun supportsSchemasInIndexDefinitions(): Boolean = false
    override fun supportsSchemasInPrivilegeDefinitions(): Boolean = false
    override fun supportsCatalogsInDataManipulation(): Boolean = false
    override fun supportsCatalogsInProcedureCalls(): Boolean = false
    override fun supportsCatalogsInTableDefinitions(): Boolean = false
    override fun supportsCatalogsInIndexDefinitions(): Boolean = false
    override fun supportsCatalogsInPrivilegeDefinitions(): Boolean = false

    override fun supportsPositionedDelete(): Boolean = false
    override fun supportsPositionedUpdate(): Boolean = false
    override fun supportsSelectForUpdate(): Boolean = false
    override fun supportsStoredProcedures(): Boolean = false
    override fun supportsSubqueriesInComparisons(): Boolean = true
    override fun supportsSubqueriesInExists(): Boolean = true
    override fun supportsSubqueriesInIns(): Boolean = true
    override fun supportsSubqueriesInQuantifieds(): Boolean = true
    override fun supportsCorrelatedSubqueries(): Boolean = true
    override fun supportsUnion(): Boolean = true
    override fun supportsUnionAll(): Boolean = true
    override fun supportsOpenCursorsAcrossCommit(): Boolean = false
    override fun supportsOpenCursorsAcrossRollback(): Boolean = false
    override fun supportsOpenStatementsAcrossCommit(): Boolean = false
    override fun supportsOpenStatementsAcrossRollback(): Boolean = false

    override fun getMaxBinaryLiteralLength(): Int = 0
    override fun getMaxCharLiteralLength(): Int = 0
    override fun getMaxColumnNameLength(): Int = 0
    override fun getMaxColumnsInGroupBy(): Int = 0
    override fun getMaxColumnsInIndex(): Int = 0
    override fun getMaxColumnsInOrderBy(): Int = 0
    override fun getMaxColumnsInSelect(): Int = 0
    override fun getMaxColumnsInTable(): Int = 0
    override fun getMaxConnections(): Int = 1
    override fun getMaxCursorNameLength(): Int = 0
    override fun getMaxIndexLength(): Int = 0
    override fun getMaxSchemaNameLength(): Int = 0
    override fun getMaxProcedureNameLength(): Int = 0
    override fun getMaxCatalogNameLength(): Int = 0
    override fun getMaxRowSize(): Int = 0
    override fun doesMaxRowSizeIncludeBlobs(): Boolean = false
    override fun getMaxStatementLength(): Int = 0
    override fun getMaxStatements(): Int = 0
    override fun getMaxTableNameLength(): Int = 0
    override fun getMaxTablesInSelect(): Int = 0
    override fun getMaxUserNameLength(): Int = 0

    override fun getDefaultTransactionIsolation(): Int = Connection.TRANSACTION_SERIALIZABLE
    override fun supportsTransactions(): Boolean = true
    override fun supportsTransactionIsolationLevel(level: Int): Boolean =
        level == Connection.TRANSACTION_SERIALIZABLE
    override fun supportsDataDefinitionAndDataManipulationTransactions(): Boolean = true
    override fun supportsDataManipulationTransactionsOnly(): Boolean = false
    override fun dataDefinitionCausesTransactionCommit(): Boolean = false
    override fun dataDefinitionIgnoredInTransactions(): Boolean = false

    override fun supportsResultSetType(type: Int): Boolean = type == ResultSet.TYPE_FORWARD_ONLY
    override fun supportsResultSetConcurrency(type: Int, concurrency: Int): Boolean =
        type == ResultSet.TYPE_FORWARD_ONLY && concurrency == ResultSet.CONCUR_READ_ONLY
    override fun ownUpdatesAreVisible(type: Int): Boolean = false
    override fun ownDeletesAreVisible(type: Int): Boolean = false
    override fun ownInsertsAreVisible(type: Int): Boolean = false
    override fun othersUpdatesAreVisible(type: Int): Boolean = false
    override fun othersDeletesAreVisible(type: Int): Boolean = false
    override fun othersInsertsAreVisible(type: Int): Boolean = false
    override fun updatesAreDetected(type: Int): Boolean = false
    override fun deletesAreDetected(type: Int): Boolean = false
    override fun insertsAreDetected(type: Int): Boolean = false
    override fun supportsBatchUpdates(): Boolean = true
    override fun supportsSavepoints(): Boolean = false
    override fun supportsNamedParameters(): Boolean = false
    override fun supportsMultipleOpenResults(): Boolean = false
    override fun supportsGetGeneratedKeys(): Boolean = true
    override fun supportsResultSetHoldability(holdability: Int): Boolean =
        holdability == ResultSet.HOLD_CURSORS_OVER_COMMIT
    override fun getResultSetHoldability(): Int = ResultSet.HOLD_CURSORS_OVER_COMMIT
    override fun locatorsUpdateCopy(): Boolean = true
    override fun supportsStatementPooling(): Boolean = false
    override fun getRowIdLifetime(): RowIdLifetime = RowIdLifetime.ROWID_UNSUPPORTED
    override fun supportsStoredFunctionsUsingCallSyntax(): Boolean = false
    override fun autoCommitFailureClosesAllResultSets(): Boolean = false
    override fun getSQLStateType(): Int = DatabaseMetaData.sqlStateSQL

    override fun isCatalogAtStart(): Boolean = true
    override fun getCatalogs(): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getSchemas(): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getSchemas(catalog: String?, schemaPattern: String?): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getTableTypes(): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getTables(catalog: String?, schemaPattern: String?, tableNamePattern: String?, types: Array<out String>?): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getColumns(catalog: String?, schemaPattern: String?, tableNamePattern: String?, columnNamePattern: String?): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getColumnPrivileges(catalog: String?, schema: String?, table: String?, columnNamePattern: String?): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getTablePrivileges(catalog: String?, schemaPattern: String?, tableNamePattern: String?): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getBestRowIdentifier(catalog: String?, schema: String?, table: String?, scope: Int, nullable: Boolean): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getVersionColumns(catalog: String?, schema: String?, table: String?): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getPrimaryKeys(catalog: String?, schema: String?, table: String?): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getImportedKeys(catalog: String?, schema: String?, table: String?): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getExportedKeys(catalog: String?, schema: String?, table: String?): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getCrossReference(
        parentCatalog: String?,
        parentSchema: String?,
        parentTable: String?,
        foreignCatalog: String?,
        foreignSchema: String?,
        foreignTable: String?,
    ): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getTypeInfo(): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getIndexInfo(catalog: String?, schema: String?, table: String?, unique: Boolean, approximate: Boolean): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getProcedures(catalog: String?, schemaPattern: String?, procedureNamePattern: String?): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getProcedureColumns(
        catalog: String?,
        schemaPattern: String?,
        procedureNamePattern: String?,
        columnNamePattern: String?,
    ): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getUDTs(catalog: String?, schemaPattern: String?, typeNamePattern: String?, types: IntArray?): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getSuperTypes(catalog: String?, schemaPattern: String?, typeNamePattern: String?): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getSuperTables(catalog: String?, schemaPattern: String?, tableNamePattern: String?): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getAttributes(
        catalog: String?,
        schemaPattern: String?,
        typeNamePattern: String?,
        attributeNamePattern: String?,
    ): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getFunctions(catalog: String?, schemaPattern: String?, functionNamePattern: String?): ResultSet =
        throw SQLFeatureNotSupportedException()
    override fun getFunctionColumns(
        catalog: String?,
        schemaPattern: String?,
        functionNamePattern: String?,
        columnNamePattern: String?,
    ): ResultSet = throw SQLFeatureNotSupportedException()
    override fun getClientInfoProperties(): ResultSet = throw SQLFeatureNotSupportedException()

    override fun isWrapperFor(iface: Class<*>?): Boolean = iface?.isInstance(this) == true
    override fun <T : Any?> unwrap(iface: Class<T>?): T {
        if (iface != null && iface.isInstance(this)) @Suppress("UNCHECKED_CAST") return this as T
        throw SQLException("Not a wrapper for $iface")
    }
}
