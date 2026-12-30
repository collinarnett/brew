{-# LANGUAGE NamedFieldPuns #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE UndecidableInstances #-}
{-# OPTIONS_GHC -Wno-orphans #-}

-- | Reads session logs through an in-memory DuckDB. A log is JSON Lines, one
-- record per line, appended to for as long as the session lives.
module RecapTriage.Query
  ( Triage (..)
  , triageLogs
  ) where

import Data.List (intersperse)
import Data.Text qualified as T
import DataFrame.Sql.DuckDB (SqlFragment, SqlQuery, ducksql, sqlFrag)
import DataFrame.Sql.DuckDB qualified as DuckDB
import DataFrame.Typed.Generic (SchemaOf, genericFromColumns, genericToColumns)
import DataFrame.Typed.Record (HasSchema (..), toRecordsTyped)

import RecapTriage

instance HasSchema Session where
  type Schema Session = SchemaOf Session
  recordsToColumns = genericToColumns
  recordsFromFrame = genericFromColumns

instance HasSchema DamagedLog where
  type Schema DamagedLog = SchemaOf DamagedLog
  recordsToColumns = genericToColumns
  recordsFromFrame = genericFromColumns

data Triage = Triage
  { sessions :: [Session]
  , damagedLogs :: [DamagedLog]
  }
  deriving stock (Eq, Show)

triageLogs :: Source -> Window -> [FilePath] -> IO Triage
triageLogs _ _ [] = pure (Triage [] [])
triageLogs source window logPaths =
  DuckDB.withConnection ":memory:" $ \connection -> do
    DuckDB.execWith connection (createRecords (schemaOf source) logPaths)
    Triage
      <$> (decode . toRecordsTyped =<< DuckDB.queryTypedWith connection (selectSessions window))
      <*> (decode . toRecordsTyped =<< DuckDB.queryTypedWith connection selectDamagedLogs)
  where
    decode = either (fail . T.unpack) pure

-- | SQL expressions over a log line's @json@.
data LogSchema = LogSchema
  { workingDirectory :: SqlFragment
  , userText :: SqlFragment
  -- ^ What a user record says, leaving out tool output.
  , isInjected :: SqlFragment
  -- ^ Over @user_text@: the program wrote it under the user role.
  }

schemaOf :: Source -> LogSchema
schemaOf Claude =
  LogSchema
    { workingDirectory = [sqlFrag| json ->> '$.cwd' |]
    , userText =
        [sqlFrag|
          CASE WHEN json ->> '$.type' = 'user' THEN
            CASE WHEN json_type(json, '$.message.content') = 'VARCHAR'
              THEN json ->> '$.message.content'
              ELSE (
                SELECT string_agg(block.value ->> '$.text', ' ')
                FROM json_each(json, '$.message.content') block
                WHERE block.value ->> '$.type' <> 'tool_result'
              )
            END
          END
        |]
    , isInjected = [sqlFrag| starts_with(user_text, '<command-') |]
    }
schemaOf Codex =
  LogSchema
    { workingDirectory =
        [sqlFrag| CASE WHEN json ->> '$.type' = 'session_meta' THEN json ->> '$.payload.cwd' END |]
    , userText =
        [sqlFrag|
          CASE WHEN json ->> '$.payload.role' = 'user' THEN (
            SELECT string_agg(block.value ->> '$.text', ' ')
            FROM json_each(json, '$.payload.content') block
            WHERE block.value ->> '$.type' = 'input_text'
          ) END
        |]
    , isInjected =
        [sqlFrag|
          (starts_with(user_text, '# AGENTS.md') OR starts_with(user_text, '<environment_context>'))
        |]
    }

-- | One row per log line. DuckDB reads a line that is not JSON as null.
createRecords :: LogSchema -> [FilePath] -> SqlQuery
createRecords LogSchema{workingDirectory, userText, isInjected} logPaths =
  [ducksql|
    CREATE TEMP TABLE records AS
    SELECT
      *,
      user_text <> '' AND NOT #{isInjected} AS is_user_turn,
      json_missing OR (time_text IS NOT NULL AND written IS NULL) AS is_malformed
    FROM (
      SELECT
        filename AS path,
        row_number() OVER () AS line,
        json IS NULL AS json_missing,
        json ->> '$.timestamp' AS time_text,
        TRY_CAST(json ->> '$.timestamp' AS TIMESTAMPTZ) AS written,
        #{workingDirectory} AS cwd,
        #{userText} AS user_text
      FROM read_ndjson_objects([#{pathList}], ignore_errors := true)
    )
  |]
  where
    pathList = mconcat (intersperse [sqlFrag|, |] [[sqlFrag|#{logPath}|] | logPath <- map T.pack logPaths])

-- | The working directory comes from the whole log, because the record that
-- carries it can predate the window.
selectSessions :: Window -> SqlQuery
selectSessions window =
  [ducksql|
    SELECT
      path,
      arg_min(cwd, line) AS cwd,
      min(written) FILTER (WHERE in_window) AS first_time,
      max(written) FILTER (WHERE in_window) AS last_time,
      count(*) FILTER (WHERE in_window) AS records,
      count(*) FILTER (WHERE in_window AND is_user_turn) AS user_turns,
      arg_min(user_text, line) FILTER (WHERE in_window AND is_user_turn) AS opening_turn
    FROM (
      SELECT *, written >= #{opens} AND written < #{closes} AS in_window
      FROM records
    )
    GROUP BY path
    HAVING count(*) FILTER (WHERE in_window) > 0
    ORDER BY path
  |]
  where
    opens = window.start
    closes = window.end

-- | A live session's last line can be read halfway through its write, so a
-- log's final line is never counted as damage.
selectDamagedLogs :: SqlQuery
selectDamagedLogs =
  [ducksql|
    SELECT path, count(*) AS malformed_lines
    FROM (SELECT *, max(line) OVER (PARTITION BY path) AS final_line FROM records)
    WHERE is_malformed AND line < final_line
    GROUP BY path
    ORDER BY path
  |]
