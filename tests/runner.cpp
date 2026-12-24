// Runs a Luau test file in the Luau VM that OmniWM vendors. Usage: runner <init.luau> <test.luau>
// Globals for the test: initSource (string) and loadChunk(source, env) -> ok, error
#include "Luau/BytecodeBuilder.h"
#include "Luau/Compiler.h"
#include "lua.h"
#include "lualib.h"

#include <cstdio>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>

static std::string slurp(const char *path) {
    std::ifstream file(path);
    if (!file) {
        std::cerr << "cannot read " << path << "\n";
        std::exit(2);
    }
    std::stringstream text;
    text << file.rdbuf();
    return text.str();
}

static int load(lua_State *L, const char *chunk, const std::string &source, int env) {
    std::string bytecode = Luau::compile(source);
    return luau_load(L, chunk, bytecode.data(), bytecode.size(), env);
}

static int loadChunk(lua_State *L) {
    size_t length = 0;
    const char *source = luaL_checklstring(L, 1, &length);
    luaL_checktype(L, 2, LUA_TTABLE);
    bool ok = load(L, "=init.luau", std::string(source, length), 2) == 0 && lua_pcall(L, 0, 0, 0) == 0;
    if (ok) {
        lua_pushboolean(L, true);
        return 1;
    }
    lua_pushboolean(L, false);
    lua_insert(L, -2);
    return 2;
}

int main(int argc, char **argv) {
    if (argc != 3) {
        std::cerr << "usage: runner <init.luau> <test.luau>\n";
        return 2;
    }
    std::string init = slurp(argv[1]);
    std::string test = slurp(argv[2]);
    lua_State *L = luaL_newstate();
    luaL_openlibs(L);
    lua_pushlstring(L, init.data(), init.size());
    lua_setglobal(L, "initSource");
    lua_pushcfunction(L, loadChunk, "loadChunk");
    lua_setglobal(L, "loadChunk");
    if (load(L, "=init_test.luau", test, 0) != 0 || lua_pcall(L, 0, 0, 0) != 0) {
        std::cerr << lua_tostring(L, -1) << "\n";
        return 1;
    }
    lua_close(L);
    return 0;
}
