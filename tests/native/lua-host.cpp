// Standalone host for SE's Lua dialect: no game string cache or debugger.
#include "lua.h"
#include "lauxlib.h"
void NoStringCache(lua_State*, TString*) {}

// Game objects for the tests. The extender hands Lua values of a type of their own (light C++
// objects), which a Lua table cannot imitate: type() says "userdata", and == calls the object even
// when the other side is a string. The type is part of SE's Lua sources, so the same one is made
// here. What an object answers is decided in tests/game-fixture.lua, through the hooks.
namespace game_objects {
    enum Kind { Object = 1, List = 2, Value = 3 };
    constexpr char const* HooksKey = "GameObjects.hooks";
    CMetatable* metatables[4]{};

    int Hook(lua_State* L, char const* name) {
        int count = lua_gettop(L);
        lua_getfield(L, LUA_REGISTRYINDEX, HooksKey);
        if (!lua_istable(L, -1)) return luaL_error(L, "game objects have no hooks yet");
        lua_getfield(L, -1, name);
        lua_remove(L, -2);
        lua_insert(L, 1);
        lua_call(L, count, LUA_MULTRET);
        return lua_gettop(L);
    }
    int Index(lua_State* L) { return Hook(L, "index"); }
    int NewIndex(lua_State* L) { return Hook(L, "newindex"); }
    int Length(lua_State* L) { return Hook(L, "len"); }
    int Equal(lua_State* L) { return Hook(L, "eq"); }
    int Less(lua_State* L) { return Hook(L, "lt"); }
    int Pairs(lua_State* L) { return Hook(L, "pairs"); }
    int ToString(lua_State* L) { return Hook(L, "tostring"); }
    int Name(lua_State* L) { return Hook(L, "name"); }

    CMetatable* Light(lua_State*, unsigned long long, unsigned long long extra) {
        auto kind = extra & 0xff;
        return kind <= Value ? metatables[kind] : nullptr;
    }

    // create(kind, id, lifetime)
    int Create(lua_State* L) {
        auto kind = luaL_checkinteger(L, 1);
        luaL_argcheck(L, kind >= Object && kind <= Value, 1, "1 object, 2 list or 3 value");
        auto id = static_cast<unsigned long long>(luaL_checkinteger(L, 2));
        auto lifetime = static_cast<unsigned long long>(luaL_checkinteger(L, 3));
        lua_pushlightcppobject(L, id, static_cast<unsigned long long>(kind) | (lifetime << 8));
        return 1;
    }
    // inspect(value) -> kind, id, lifetime, or nothing for any other value
    int Inspect(lua_State* L) {
        if (lua_type(L, 1) != LUA_TLIGHTCPPOBJECT) return 0;
        unsigned long long extra = 0;
        auto id = lua_tolightcppobject(L, 1, &extra);
        lua_pushinteger(L, static_cast<lua_Integer>(extra & 0xff));
        lua_pushinteger(L, static_cast<lua_Integer>(id));
        lua_pushinteger(L, static_cast<lua_Integer>(extra >> 8));
        return 3;
    }
    int SetHooks(lua_State* L) {
        luaL_checktype(L, 1, LUA_TTABLE);
        lua_settop(L, 1);
        lua_setfield(L, LUA_REGISTRYINDEX, HooksKey);
        return 0;
    }

    void Open(lua_State* L) {
        lua_setup_cppobjects(L, nullptr, nullptr, &Light, nullptr, nullptr, nullptr);
        for (int kind = Object; kind <= Value; ++kind) {
            auto table = metatables[kind] = lua_alloc_cmetatable(L);
            lua_cmetatable_set(L, table, TM_INDEX, &Index);
            lua_cmetatable_set(L, table, TM_NEWINDEX, &NewIndex);
            lua_cmetatable_set(L, table, TM_EQ, &Equal);
            lua_cmetatable_set(L, table, TM_TOSTRING, &ToString);
            lua_cmetatable_set(L, table, TM_NAME, &Name);
            // Only lists have a length, and an entity or an enum value cannot be walked.
            if (kind == List) lua_cmetatable_set(L, table, TM_LEN, &Length);
            if (kind == Value) lua_cmetatable_set(L, table, TM_LT, &Less);
            else lua_cmetatable_set(L, table, TM_PAIRS, &Pairs);
        }
        lua_newtable(L);
        lua_pushcfunction(L, &Create); lua_setfield(L, -2, "create");
        lua_pushcfunction(L, &Inspect); lua_setfield(L, -2, "inspect");
        lua_pushcfunction(L, &SetHooks); lua_setfield(L, -2, "hooks");
        lua_setglobal(L, "GameObjects");
    }
}

lua_State* NewTestState() {
    auto* state = luaL_newstate();
    if (state) {
        lua_setup_strcache(state, NoStringCache, NoStringCache);
        game_objects::Open(state);
    }
    return state;
}
void nse_lua_report_handled_error(lua_State*) {}
#define luaL_newstate NewTestState
#include "lua.c"
