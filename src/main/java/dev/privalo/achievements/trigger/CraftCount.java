package dev.privalo.achievements.trigger;

import org.bukkit.event.inventory.CraftItemEvent;
import org.bukkit.inventory.ItemStack;
import org.bukkit.inventory.PlayerInventory;

/** How many items a click on the result slot really crafts: the event also fires when nothing can be taken. */
final class CraftCount {

    private CraftCount() {
        throw new AssertionError("Utility class");
    }

    static int items(CraftItemEvent event) {
        ItemStack result = event.getCurrentItem();
        if (result == null || result.getType().isAir()) {
            return 0;
        }
        int amount = result.getAmount();
        PlayerInventory inventory = event.getWhoClicked().getInventory();
        return switch (event.getClick()) {
            case LEFT, RIGHT -> fitsCursor(event.getCursor(), result) ? amount : 0;
            case SHIFT_LEFT, SHIFT_RIGHT -> amount * Math.min(byIngredients(event), byRoom(inventory, result));
            case NUMBER_KEY -> empty(inventory.getItem(event.getHotbarButton())) ? amount : 0;
            case SWAP_OFFHAND -> empty(inventory.getItemInOffHand()) ? amount : 0;
            case DROP, CONTROL_DROP -> empty(event.getCursor()) ? amount : 0;
            default -> 0;
        };
    }

    private static boolean empty(ItemStack stack) {
        return stack == null || stack.getType().isAir();
    }

    private static boolean fitsCursor(ItemStack cursor, ItemStack result) {
        return empty(cursor) || (cursor.isSimilar(result) && cursor.getAmount() + result.getAmount() <= result.getMaxStackSize());
    }

    private static int byIngredients(CraftItemEvent event) {
        int crafts = Integer.MAX_VALUE;
        for (ItemStack ingredient : event.getInventory().getMatrix()) {
            if (!empty(ingredient)) {
                crafts = Math.min(crafts, ingredient.getAmount());
            }
        }
        return crafts == Integer.MAX_VALUE ? 1 : crafts;
    }

    /** Crafts whose result finds room; the last one may fit only in part. */
    private static int byRoom(PlayerInventory inventory, ItemStack result) {
        int max = result.getMaxStackSize();
        int room = 0;
        for (ItemStack stack : inventory.getStorageContents()) {
            if (empty(stack)) {
                room += max;
            } else if (stack.isSimilar(result)) {
                room += Math.max(0, max - stack.getAmount());
            }
        }
        return (room + result.getAmount() - 1) / result.getAmount();
    }
}
