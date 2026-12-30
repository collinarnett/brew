module Main (main) where

import Control.Monad (filterM, unless)
import Data.ByteString.Lazy.Char8 qualified as LBC
import Data.List (sort)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO.Utf8 qualified as TIO
import System.Directory (doesDirectoryExist, getHomeDirectory, getModificationTime, listDirectory)
import System.Environment (getArgs)
import System.Exit (ExitCode (..), die, exitWith)
import System.FilePath (takeExtension, (</>))
import System.IO (stderr)
import System.Process.Typed (proc, readProcessStdout_)

import RecapTriage
import RecapTriage.Query
main :: IO ()
main = do
  window <- getArgs >>= windowFromArgs
  home <- getHomeDirectory
  claudeLogs <- findClaudeLogs home
  codexLogs <- findCodexLogs home
  claude <- triage Claude window claudeLogs
  codex <- triage Codex window codexLogs
  unless (null (claude <> codex)) (exitWith (ExitFailure 1))

windowFromArgs :: [String] -> IO Window
windowFromArgs [start, end] = either die pure (parseWindow start end)
windowFromArgs _ = do
  TIO.hPutStrLn stderr "usage: recap-triage START_ISO END_ISO_EXCL"
  exitWith (ExitFailure 2)

-- | Prints a row per session and names the damaged logs on stderr, returning
-- them. A log's last write is no earlier than its newest record, so one last
-- written before the window opens is left out unread.
triage :: Source -> Window -> [FilePath] -> IO [DamagedLog]
triage source window logPaths = do
  recent <- filterM (fmap (>= window.start) . getModificationTime) logPaths
  result <- triageLogs source window recent
  mapM_ (TIO.putStrLn . renderSession source) result.sessions
  mapM_ (TIO.hPutStrLn stderr . renderDamagedLog) result.damagedLogs
  pure result.damagedLogs

-- | Logs sit directly inside a project directory. Deeper ones belong to
-- subagents, whose work the parent session already covers.
findClaudeLogs :: FilePath -> IO [FilePath]
findClaudeLogs home = do
  present <- doesDirectoryExist root
  if present
    then do
      projects <- children root >>= filterM doesDirectoryExist
      filter ((== ".jsonl") . takeExtension) . concat <$> traverse children projects
    else pure []
  where
    root = home </> ".claude" </> "projects"
    children dir = map (dir </>) . sort <$> listDirectory dir

-- | Any project can hold its own @.codex@, so the whole home is searched.
-- Unreadable directories are pruned, which leaves a failing exit status to
-- mean the search itself failed.
findCodexLogs :: FilePath -> IO [FilePath]
findCodexLogs home =
  sort . map (T.unpack . TE.decodeUtf8Lenient . LBC.toStrict) . filter (not . LBC.null) . LBC.split '\0'
    <$> readProcessStdout_
      ( proc
          "find"
          [ home, "-ignore_readdir_race"
          , "-type", "d", "!", "-readable", "-prune"
          , "-o", "-type", "f", "-path", "*/.codex/sessions/*", "-name", "rollout-*.jsonl", "-print0"
          ]
      )
