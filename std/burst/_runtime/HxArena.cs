// Runtime of Reflaxe/Burst. Unmanaged, usable from Burst code.
#pragma warning disable

namespace Reflaxe.Burst
{
    /// <summary>
    /// Raw memory, from Unity when there is one, from .NET otherwise (the
    /// generated code is then plain unsafe C# that runs anywhere).
    /// </summary>
    public static unsafe class HxMem
    {
        public static void* Alloc(long size)
        {
#if UNITY_2019_1_OR_NEWER
            void* p = global::Unity.Collections.LowLevel.Unsafe.UnsafeUtility.Malloc(size, 16, global::Unity.Collections.Allocator.Persistent);
            global::Unity.Collections.LowLevel.Unsafe.UnsafeUtility.MemClear(p, size);
            return p;
#else
            void* p = global::System.Runtime.InteropServices.NativeMemory.AlignedAlloc((nuint)size, 16);
            global::System.Runtime.InteropServices.NativeMemory.Clear(p, (nuint)size);
            return p;
#endif
        }

        public static void Free(void* p)
        {
#if UNITY_2019_1_OR_NEWER
            global::Unity.Collections.LowLevel.Unsafe.UnsafeUtility.Free(p, global::Unity.Collections.Allocator.Persistent);
#else
            global::System.Runtime.InteropServices.NativeMemory.AlignedFree(p);
#endif
        }
    }

    public unsafe struct HxArenaBlock
    {
        public HxArenaBlock* next;
        public byte* cursor;
        public byte* end;
    }

    /// <summary>
    /// The memory of an object and of everything it created. It is given
    /// back at once when the arena is destroyed. Used by one thread at a time.
    /// </summary>
    public unsafe struct HxArena
    {
        const long BlockSize = 4096;

        public HxArenaBlock* first;

        /// <summary>Bytes taken from the system, for the tests.</summary>
        public long reserved;

        public static HxArena* Create()
        {
            HxArena* arena = (HxArena*)HxMem.Alloc(sizeof(HxArena));
            arena->first = null;
            arena->reserved = sizeof(HxArena);
            return arena;
        }

        public static void Destroy(HxArena* arena)
        {
            if (arena == null) return;
            HxArenaBlock* block = arena->first;
            while (block != null)
            {
                HxArenaBlock* next = block->next;
                HxMem.Free(block);
                block = next;
            }
            HxMem.Free(arena);
        }

        /// <summary>Zeroed memory, aligned on 16 bytes.</summary>
        public static void* Alloc(HxArena* arena, long size)
        {
            if (size < 0) size = 0;
            size = (size + 15) & ~15L;
            HxArenaBlock* block = arena->first;
            if (block == null || block->end - block->cursor < size)
            {
                long header = (sizeof(HxArenaBlock) + 15) & ~15L;
                long capacity = size > BlockSize ? size : BlockSize;
                block = (HxArenaBlock*)HxMem.Alloc(header + capacity);
                block->cursor = (byte*)block + header;
                block->end = block->cursor + capacity;
                block->next = arena->first;
                arena->first = block;
                arena->reserved += header + capacity;
            }
            void* result = block->cursor;
            block->cursor += size;
            return result;
        }
    }

    /// <summary>
    /// haxe.ds.Vector: a fixed number of elements in the arena of the object
    /// that created it. Copying it copies the handle, not the elements.
    /// </summary>
    public unsafe struct HxVector<T> where T : unmanaged
    {
        public T* ptr;
        public int length;

        public static HxVector<T> Alloc(HxArena* arena, int length)
        {
            HxVector<T> result;
            if (length < 0) length = 0;
            result.ptr = (T*)HxArena.Alloc(arena, (long)length * sizeof(T));
            result.length = length;
            return result;
        }
    }
}
