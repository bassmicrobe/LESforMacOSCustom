--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

local writeAtomic = require("util.atomicfile")

-- Converts a file to a newline-separated index table
function fileToTable(filePath, retTable)
  local fileHdl = io.open(filePath, "r")
  if not fileHdl then
    return false
  end
  local lines = {}
  local read = pcall(function()
    for line in fileHdl:lines() do lines[#lines + 1] = line end
  end)
  local closed = fileHdl:close()
  if not read or not closed then
    print("fileToTable(): failed to read or close input file")
    return false
  end
  table.move(lines, 1, #lines, #retTable + 1, retTable)
  return true
end

-- Converts an index table into a newline-seperated file.
-- WARNING: tableToFile does not append, it overwrites.
-- The write is ATOMIC: contents are written to a sibling temp file and then
-- os.rename()'d over the destination, so an interrupted/failed save never
-- leaves a half-written (corrupt) file behind. os.rename is atomic on the
-- same filesystem; the temp file lives next to the target to guarantee that.
---@param filePath string
---@param retTable table
---@return boolean ok
function tableToFile(filePath, retTable)
  local function secure(path)
    if type(SetSecureFileMode) == "function" then return SetSecureFileMode(path) end
    return os.execute("/bin/chmod 600 " .. strQuote(path)) == true
  end
  return writeAtomic(filePath, function(file)
    local maxIdx = 0
    for k in pairs(retTable) do
      if type(k) == "number" and k > maxIdx then maxIdx = k end
    end
    for idx = 1, maxIdx do
      local value = retTable[idx]
      if value ~= nil and not file:write(value, "\n") then return false end
    end
    return true
  end, _ENV, secure)
end

-- Checks if a file is present
function ioIsFilePresent(fileName)
  local fileHdl = io.open(fileName, "r")
  if fileHdl ~= nil then
      fileHdl:close()
      return true
  else
      return false
  end
end
