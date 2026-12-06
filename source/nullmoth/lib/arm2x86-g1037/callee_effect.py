''
from dataclasses import dataclass, field
import re

@dataclass
class Node:
    kind: str
    children: list = field(default_factory=list)

class UnknownCalleeEffect(ValueError):
    pass

def parse_tree(text):
    roots, stack = [], []
    for line in text.splitlines():
        m = re.match(r'^( *)kind=([A-Za-z0-9_]+)(?:,|$)', line)
        if not m:
            continue
        depth, node = len(m[1]), Node(m[2])
        while stack and stack[-1][0] >= depth:
            stack.pop()
        (stack[-1][1].children if stack else roots).append(node)
        stack.append((depth, node))
    if len(roots) != 1 or roots[0].kind != 'Global':
        raise UnknownCalleeEffect('not one demangled Global')
    return roots[0]



WRAPPERS = {'Global', 'DispatchThunk', 'MethodDescriptor', 'ProtocolWitness',
            'CurryThunk', 'PartialApplyForwarder', 'PartialApplyObjCForwarder'}
DECLARATIONS = {'Function', 'Constructor', 'Allocator', 'Getter', 'Setter',
                'ReadAccessor', 'ModifyAccessor', 'Subscript'}
TYPE_WRAPPERS = {'Type', 'DependentGenericType'}

def outer_async_effect(text):
    node = parse_tree(text)
    while node.kind in WRAPPERS:
        candidates = [c for c in node.children
                      if c.kind in WRAPPERS or c.kind in DECLARATIONS]
        if len(candidates) != 1:
            raise UnknownCalleeEffect('ambiguous declaration wrapper')
        node = candidates[0]
    if node.kind not in DECLARATIONS:
        raise UnknownCalleeEffect('unsupported declaration kind ' + node.kind)


    candidates = [c for c in node.children if c.kind == 'Type']
    if len(candidates) != 1:
        raise UnknownCalleeEffect('declaration has no unique function Type')
    node = candidates[0]
    while node.kind in TYPE_WRAPPERS:
        candidates = [c for c in node.children
                      if c.kind in TYPE_WRAPPERS or c.kind == 'FunctionType']
        if len(candidates) != 1:
            raise UnknownCalleeEffect('unsupported outer type shape')
        node = candidates[0]
    if node.kind != 'FunctionType':
        raise UnknownCalleeEffect('outer type is not FunctionType')
    return any(c.kind == 'AsyncAnnotation' for c in node.children)

def calling_convention(symbol, *, async_companion=False, async_runtime=(),
                       sync_swift_runtime=(), expanded_tree=None):
    if symbol in async_runtime or async_companion:
        return 3
    if symbol in sync_swift_runtime:
        return 2
    if symbol.lstrip('_').startswith('$s'):
        if expanded_tree is None:
            raise UnknownCalleeEffect('mangled symbol requires callee tree')
        return 3 if outer_async_effect(expanded_tree) else 2
    return 1

def emitted_hint(convention):
    return 5 if convention == 3 else convention
